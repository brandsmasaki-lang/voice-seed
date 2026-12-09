#if SPEECH_CPP
import AVFoundation
import Foundation

/// One Metal model per process. Requests and model access stay off the main actor.
actor Parakeet {
    static let shared = Parakeet()
    static let name = "parakeet-tdt_ctc-0.6b-ja (Q8_0)"
    private var model: OpaquePointer?
    private var detector: OpaquePointer?
    private var device = ""

    private var shuttingDown = false

    // GGML destroys its Metal device at process exit, after models must be freed.
    func shutdown() {
        shuttingDown = true
        unload()
    }

    func unload() {
        if let model { speech_model_free(model) }
        if let detector { speech_model_free(detector) }
        detector = nil
        model = nil
    }

    private func check(_ status: speech_status) throws {
        guard status == SPEECH_OK else {
            let reason = speech_last_error().map { String(cString: $0) } ?? "処理に失敗しました。"
            throw VoiceError.message("speech.cpp　" + reason)
        }
    }

    @discardableResult func prepare() throws -> String {
        guard !shuttingDown else { throw CancellationError() }
        if model != nil { return device }
        guard let url = Bundle.main.url(forResource: "parakeet-ja", withExtension: "gguf") else {
            throw VoiceError.message("アプリに日本語モデルがありません。設定でApple標準に切り替えるか、アプリを再インストールしてください。")
        }
        var params: OpaquePointer?
        try check(speech_load_params_new(&params))
        defer { speech_load_params_free(params) }
        try check(speech_load_params_set_device(params, "gpu"))
        var loaded: OpaquePointer?
        try check(speech_model_load(url.path, params, &loaded))
        var info: OpaquePointer?
        do { try check(speech_model_get_info(loaded, &info)) }
        catch { speech_model_free(loaded); throw error }
        defer { speech_model_info_free(info) }
        do {
            guard let vadURL = Bundle.main.url(forResource: "silero-vad", withExtension: "gguf") else {
                throw VoiceError.message("アプリに発話検出モデルがありません。")
            }
            // Keep the small detector off Metal. Only Parakeet needs the GPU.
            try check(speech_load_params_set_device(params, "cpu"))
            try check(speech_model_load(vadURL.path, params, &detector))
        } catch { speech_model_free(loaded); throw error }
        device = String(cString: speech_model_info_device(info))
        model = loaded
        return device
    }

    /// Reject non-speech acoustically, without filtering any recognized words.
    /// Keep generous consonant context and the original clock for short replies.
    private func speechRange(in samples: [Float]) throws -> Range<Int>? {
        guard let detector else { throw VoiceError.message("発話検出の準備ができていません。") }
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
            throw VoiceError.message("発話検出が途中で終了しました。")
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

    private func decode(_ samples: [Float]) throws -> String {
        try Task.checkCancellation()
        guard let model else { throw VoiceError.message("日本語モデルが未準備です。") }
        var request: OpaquePointer?
        try check(speech_request_new(model, &request))
        defer { speech_request_free(request) }
        // Supply trailing context in memory. This does not extend microphone capture.
        var padded = samples + [Float](repeating: 0, count: 8_000)
        guard let speech = try speechRange(in: padded) else { return "" }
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
            throw VoiceError.message("音声認識が途中で終了しました。")
        }
        return String(cString: text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Analyze 20 ms frames regardless of the audio tap size. Only final segments
    /// enter the transcript. A preview never becomes a second copy of the text.
    func recognize(_ stream: AsyncThrowingStream<AVAudioPCMBuffer, Error>,
                   preview: @MainActor @Sendable (String) -> Void) async throws -> String {
        var transcript = TranscriptBuffer(paragraphPause: 1.2)
        var samples = [Float]()
        var frame = [Float]()
        var position = 0, lastVoice = 0, firstVoice = 0, nextPreview = 0
        func commit() throws {
            guard !samples.isEmpty else { return }
            let text = try decode(samples)
            if !text.isEmpty {
                transcript.update(start: Double(firstVoice) / 16000, end: Double(lastVoice) / 16000,
                                  text: text, isFinal: true)
            }
            samples.removeAll(keepingCapacity: true)
        }
        for try await buffer in stream {
            try Task.checkCancellation()
            guard let data = buffer.floatChannelData?[0] else { throw VoiceError.message("音声形式が異なります。") }
            for sample in UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)) {
                frame.append(sample)
                guard frame.count == 320 else { continue }
                position += frame.count
                let quiet = !frame.contains { abs($0) >= 0.01 }
                if !quiet {
                    if samples.isEmpty { firstVoice = position - frame.count; nextPreview = position + 16_000 }
                    lastVoice = position
                }
                if !samples.isEmpty || !quiet { samples += frame }
                frame.removeAll(keepingCapacity: true)
                if samples.isEmpty { continue }
                let silence = position - lastVoice
                if ParakeetPunctuation.shouldCommit(samples: samples.count, silence: silence) {
                    try commit()
                    await preview(ParakeetPunctuation.repair(transcript.preview))
                } else if position >= nextPreview && !quiet {
                    let partial = try decode(samples)
                    if !partial.isEmpty {
                        var draft = transcript
                        draft.update(start: Double(firstVoice) / 16_000, end: Double(lastVoice) / 16_000,
                                     text: partial, isFinal: false)
                        await preview(ParakeetPunctuation.repair(draft.preview))
                    }
                    nextPreview = position + 24_000
                }
            }
        }
        if !samples.isEmpty { samples += frame; try commit() }
        try Task.checkCancellation()
        let text = ParakeetPunctuation.repair(transcript.finalText)
        return JapaneseSentenceEnding.complete(DeveloperTermCorrection.apply(text))
    }
}
#endif
