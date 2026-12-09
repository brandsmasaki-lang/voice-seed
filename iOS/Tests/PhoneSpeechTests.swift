import AVFoundation
import SwiftUI

/// Simulator-only host. Reads bundled fixtures, never activates the microphone or a shared container.
@main
struct PhoneSpeechTests: App {
    @State private var status = "Testing…"
    @State private var started = false

    var body: some Scene {
        WindowGroup {
            Text(status).task { @MainActor in
                guard !started else { return }
                started = true
                await run()
            }
        }
    }

    @MainActor private func run() async {
        var results = [[String: Any]]()
        var report: [String: Any] = ["passed": false]
        do {
            let engine = PhoneParakeet()
            let pauses = Bundle.main.url(forResource: "onset-phrase", withExtension: "wav") != nil
            let names = pauses ? ["onset-phrase", "format-phrase", "phrase-join", "two-sentences", "recognition", "auto-paragraph"]
                : ["meeting", "silence", "line-break", "soft-onset", "delayed-start", "one-second-delay"]
            for name in names {
                results.append(try await replay(name, using: engine))
            }
            report["passed"] = results.allSatisfy { $0["passed"] as? Bool == true }
        } catch {
            report["error"] = error.localizedDescription
        }
        report["cases"] = results
        status = report["passed"] as? Bool == true ? "PASS" : "FAIL"
        do {
            let runID = Bundle.main.object(forInfoDictionaryKey: "SpeechTestRun") as! String
            let url = URL.documentsDirectory.appendingPathComponent(runID + ".json")
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
        } catch {
            status = error.localizedDescription
        }
    }

    @MainActor private func replay(_ name: String, using engine: PhoneParakeet) async throws -> [String: Any] {
        let silence = name == "silence"
        let lineBreak = name == "line-break"
        let checkPauses = Bundle.main.url(forResource: "onset-phrase", withExtension: "wav") != nil
        let autoParagraph = name == "auto-paragraph"
        let fixture = checkPauses ? (autoParagraph ? "two-sentences" : name) : (silence ? "silence" : "meeting")
        guard let url = Bundle.main.url(forResource: fixture, withExtension: "wav") else {
            throw DictationFailure.message("Missing WAV fixture")
        }
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        let begin = ProcessInfo.processInfo.systemUptime
        let capture = try await OnDeviceCapture.prepare(using: engine, automaticParagraphs: autoParagraph)
        defer { capture.cancel() }
        guard let pump = capture.pump,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(rate * 0.04))
        else { throw DictationFailure.message("Unable to prepare capture") }
        var previewCount = 0
        capture.onPreview = { if !$0.isEmpty { previewCount += 1 } }
        capture.start()
        let start = ProcessInfo.processInfo.systemUptime
        let pause = Bundle.main.object(forInfoDictionaryKey: "SpeechTestBreak") as! Double
        var inserted = false
        let soft = name == "soft-onset"
        let delayed = name == "delayed-start" || name == "one-second-delay"
        let attachDelay = name == "one-second-delay" ? 1.0 : 0.32
        let router = AudioTapRouter()
        router.reset(standby: true)
        let origin = AVAudioTime.hostTime(forSeconds: 10)
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: buffer.frameCapacity)
            guard buffer.frameLength > 0 else { throw DictationFailure.message("Unexpected end of fixture") }
            let due = start + Double(file.framePosition) / rate
            let delay = due - ProcessInfo.processInfo.systemUptime
            if !checkPauses && delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            if soft, let samples = buffer.floatChannelData?[0] {
                let startFrame = file.framePosition - Int64(buffer.frameLength)
                for i in 0..<Int(buffer.frameLength) where startFrame + Int64(i) < Int64(rate * 0.60) {
                    samples[i] *= 0.012
                }
            }
            if delayed {
                let firstFrame = file.framePosition - Int64(buffer.frameLength)
                let sampleTime = origin + AVAudioTime.hostTime(forSeconds: Double(firstFrame) / rate)
                router.receive(buffer, at: sampleTime)
                if file.framePosition == Int64(rate * attachDelay) {
                    let now = origin + AVAudioTime.hostTime(forSeconds: attachDelay)
                    capture.start(replayed: router.begin(pump, from: origin, now: now))
                }
            } else { pump.enqueue(buffer) }
            if lineBreak, !inserted, Double(file.framePosition) / rate >= pause, let date = capture.startedAt {
                _ = capture.insertLineBreak(at: date.addingTimeInterval(pause))
                inserted = true
            }
        }
        let released = ProcessInfo.processInfo.systemUptime
        let earlyPreviews = previewCount
        var noSpeech = false
        var lines = [String]()
        do { lines = try await capture.finish() }
        catch DictationFailure.noSpeech { noSpeech = true }
        let finished = ProcessInfo.processInfo.systemUptime
        let audio = await pump.inputDiagnostics()
        let text = lines.joined(separator: "\n")
        if checkPauses {
            let output = lines.map {
                let original = TextPipeline.process(PhoneSentenceJoin.repair($0), entries: [], removeFillers: true)
                let candidate = LocalPunctuationModel.refine(original)
                return TextPipeline.acceptsRefinement(original: original, candidate: candidate, dictionary: []) ? candidate : original
            }.joined(separator: "\n")
            let stops = output.filter { $0 == "。" }.count
            let expected = fixture == "two-sentences" ? 2 : 1
            let breaks = output.filter { $0 == "\n" }.count
            let phrases = ["onset-phrase": ["音を", "なくなりました"], "format-phrase": ["音声入力", "改行"],
                           "phrase-join": ["来週", "資料を送ってください"], "two-sentences": ["よね。", "次の予定"],
                           "recognition": ["音声入力", "精度を改善"]]
            let intact = phrases[fixture]?.allSatisfy { output.contains($0) } == true
            return ["case": name, "text": output, "raw": text, "stops": stops,
                    "passed": !noSpeech && intact && breaks == (autoParagraph ? 1 : 0) &&
                        stops == expected && audio.frames == UInt64(file.length)]
        }
        let onset = ["明日の", "あしたの", "あすの"].contains { text.hasPrefix($0) }
        let words = onset && ["打ち合わせ", "資料", "ください"].allSatisfy { text.contains($0) }
        let split = !lineBreak || (lines.count == 2 && lines[0].hasSuffix("です。") && lines[1].hasPrefix("資料"))
        let passed = silence ? noSpeech && previewCount == 0 && audio.peakLevel == 0
            : !noSpeech && earlyPreviews > 0 && words && split && audio.peakLevel > 0
        var result: [String: Any] = [
            "case": name, "passed": passed && audio.frames == UInt64(file.length),
            "startIntact": onset, "frames": audio.frames, "durationMs": Int(Double(file.length) * 1000 / rate), "sampleRate": rate,
            "prepareMs": Int((start - begin) * 1000), "releaseToFinalMs": Int((finished - released) * 1000),
            "previewsBeforeRelease": earlyPreviews, "noSpeech": noSpeech, "text": text
        ]
        if let ms = capture.previewMilliseconds { result["firstPreviewMs"] = Int(ms) }
        return result
    }
}
