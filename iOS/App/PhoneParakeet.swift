#if os(iOS)
import Foundation

/// One recognizer per microphone session. No model or audio in the keyboard extension.
/// CPU inference also works while another app is in front and GPU access is restricted.
actor PhoneParakeet {
    struct Token: Sendable {
        let text: String
        let start: Double
        let end: Double
    }

    struct Result: Sendable {
        let text: String
        let tokens: [Token]
        static let empty = Result(text: "", tokens: [])
    }

    static var bundled: Bool {
        Bundle.main.url(forResource: "parakeet-ja", withExtension: "gguf") != nil &&
            Bundle.main.url(forResource: "silero-vad", withExtension: "gguf") != nil
    }
    static let missing = "アプリに日本語の認識モデルが見つかりません。アプリを更新してください。"

    private var model: OpaquePointer?
    private var detector: OpaquePointer?

    deinit {
        if let model { speech_model_free(model) }
        if let detector { speech_model_free(detector) }
    }

    private func check(_ status: speech_status) throws {
        guard status == SPEECH_OK else {
            let reason = speech_last_error().map { String(cString: $0) } ?? "処理に失敗しました。"
            throw DictationFailure.message("speech.cpp　" + reason)
        }
    }

    func prepare() throws {
        try Task.checkCancellation()
        if model != nil { return }
        guard let url = Bundle.main.url(forResource: "parakeet-ja", withExtension: "gguf"),
              let vadURL = Bundle.main.url(forResource: "silero-vad", withExtension: "gguf") else {
            throw DictationFailure.message(Self.missing)
        }
        var params: OpaquePointer?
        try check(speech_load_params_new(&params))
        defer { speech_load_params_free(params) }
        try check(speech_load_params_set_device(params, "cpu"))
        try check(speech_load_params_set_threads(params, 1))
        var vad: OpaquePointer?
        try check(speech_model_load(vadURL.path, params, &vad))
        do {
            try Task.checkCancellation()
            try check(speech_load_params_set_threads(params, Int32(min(4, ProcessInfo.processInfo.activeProcessorCount))))
            try check(speech_model_load(url.path, params, &model))
        } catch { speech_model_free(vad); throw error }
        detector = vad
    }

    /// Reject non-speech acoustically, without filtering any recognized words.
    /// Keep generous consonant context and the original clock for short replies.
    private func speechRange(in samples: [Float]) throws -> Range<Int>? {
        guard let detector else { throw DictationFailure.message("発話検出の準備ができていません。") }
        var request: OpaquePointer?
        try check(speech_request_new(detector, &request))
        defer { speech_request_free(request) }
        try check(speech_request_set_float(request, SPEECH_OPT_THRESHOLD, 0.35))
        try check(speech_request_set_int(request, SPEECH_OPT_MIN_SPEECH_DURATION_MS, 50))
        try check(speech_request_set_int(request, SPEECH_OPT_SPEECH_PAD_MS, 100))
        try samples.withUnsafeBufferPointer {
            try check(speech_request_set_audio(request, $0.baseAddress, $0.count, 16_000))
            try check(speech_detect(request))
        }
        try Task.checkCancellation()
        guard let result = speech_request_result(request), speech_result_stop(result) == SPEECH_STOP_COMPLETE else {
            throw DictationFailure.message("発話検出が途中で終了しました。")
        }
        let count = speech_result_segment_count(result)
        guard count > 0 else { return nil }
        var start = 0.0, end = 0.0, unused = 0.0
        var label: UnsafePointer<CChar>?
        try check(speech_result_segment(result, 0, &start, &unused, &label))
        try check(speech_result_segment(result, count - 1, &unused, &end, &label))
        let lo = max(0, Int((start * 16_000).rounded(.down)))
        let hi = min(samples.count, Int((end * 16_000).rounded(.up)))
        return lo < hi ? lo..<hi : nil
    }

    private func decode(_ samples: [Float]) throws -> Result {
        try Task.checkCancellation()
        guard let model else { throw DictationFailure.message("日本語モデルが未準備です。") }
        var request: OpaquePointer?
        try check(speech_request_new(model, &request))
        defer { speech_request_free(request) }
        try check(speech_request_set_bool(request, SPEECH_OPT_TIMESTAMPS, 1))
        // Supply trailing context in memory. This does not extend microphone capture.
        var padded = samples + [Float](repeating: 0, count: 8_000)
        guard let speech = try speechRange(in: padded) else { return .empty }
        // Silence only separate noises beyond the speech margins. Preserve pauses
        // between words and avoid shifting the frame boundaries of the recognizer.
        for i in 0..<speech.lowerBound { padded[i] = 0 }
        for i in speech.upperBound..<padded.count { padded[i] = 0 }
        try padded.withUnsafeBufferPointer {
            try check(speech_request_set_audio(request, $0.baseAddress, $0.count, 16_000))
            try check(speech_transcribe(request))
        }
        try Task.checkCancellation()
        guard let result = speech_request_result(request), speech_result_stop(result) == SPEECH_STOP_COMPLETE,
              let text = speech_result_text(result) else {
            throw DictationFailure.message("音声認識が途中で終了しました。")
        }
        // Copy the tokens while the speech.cpp request still owns the C strings.
        let raw = String(cString: text)
        var tokens: [Token] = []
        for index in 0..<speech_result_token_count(result) {
            var start = 0.0, end = 0.0
            var piece: UnsafePointer<CChar>?
            try check(speech_result_token(result, index, &start, &end, &piece))
            if let piece, start.isFinite, end.isFinite, end >= start {
                tokens.append(Token(text: String(cString: piece), start: start, end: end))
            }
        }
        if tokens.map(\.text).joined() != raw { tokens = [] }
        return Result(text: raw, tokens: tokens)
    }

    /// Decode bounded chunks on quiet boundaries. A preview never enters the final text twice.
    func recognize(_ stream: AsyncThrowingStream<[Float], Error>,
                   manualBreak: @MainActor @Sendable (Double, Double) -> Bool,
                   receive: @MainActor @Sendable (Result, Double, Double, Bool) async -> Void) async throws {
        var samples: [Float] = []
        var frame: [Float] = []
        // Keep at most one second of quiet, *already requested* speech. The
        // onset threshold only schedules inference; it must not trim a word.
        var lead: [[Float]] = []
        var position = 0, lastVoice = 0, firstVoice = 0, nextPreview = 0
        for try await buffer in stream {
            try Task.checkCancellation()
            for sample in buffer {
                frame.append(sample)
                guard frame.count == 320 else { continue }
                position += frame.count
                let quiet = !frame.contains { abs($0) >= 0.01 }
                if !quiet {
                    if samples.isEmpty {
                        let prefixCount = lead.count * frame.count
                        firstVoice = position - frame.count - prefixCount
                        nextPreview = position + 6_400
                        if !lead.isEmpty {
                            let peak = lead.reduce(Float.zero) { level, part in
                                max(level, part.reduce(Float.zero) { max($0, abs($1)) })
                            }
                            // Lift a soft onset only when a stronger frame follows.
                            // Never drive silence or low-level hiss into the detector.
                            let gain: Float = peak >= 0.001 ? min(12, 0.06 / peak) : 1
                            for part in lead { samples.append(contentsOf: part.map { $0 * gain }) }
                            lead.removeAll(keepingCapacity: true)
                        }
                    }
                    lastVoice = position
                }
                if !samples.isEmpty || !quiet {
                    samples += frame
                } else if lastVoice == 0 {
                    if lead.count == 50 { lead.removeFirst() }
                    lead.append(frame)
                }
                frame.removeAll(keepingCapacity: true)
                if samples.isEmpty { continue }
                let silence = position - lastVoice
                // Short breaths are not sentence boundaries. Keep their context
                // for the next decode, without delaying the stop button or first preview.
                // An explicit Return in a pause is a real boundary. Decode the
                // two sides separately rather than splitting a word by token time.
                var requestedBreak = false
                if silence >= 1_600 && silence % 1_600 == 0 {
                    requestedBreak = await manualBreak(Double(lastVoice) / 16_000, Double(position) / 16_000)
                }
                let final = requestedBreak || silence >= 16_000 || (samples.count >= 128_000 && silence >= 8_000)
                    || samples.count >= 240_000
                if final || (position >= nextPreview && !quiet) {
                    let result = try decode(samples)
                    await receive(result, Double(firstVoice) / 16_000, Double(lastVoice) / 16_000, final)
                    if final { samples.removeAll(keepingCapacity: true) }
                    else {
                        let retry = result.text.isEmpty ? 5_120 : (samples.count < 16_000 ? 11_200 : max(24_000, samples.count / 2))
                        nextPreview = position + retry
                    }
                }
            }
        }
        try Task.checkCancellation()
        if !samples.isEmpty {
            samples += frame
            let result = try decode(samples)
            await receive(result, Double(firstVoice) / 16_000, Double(lastVoice) / 16_000, true)
        }
        try Task.checkCancellation()
    }
}
#endif
