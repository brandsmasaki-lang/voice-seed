#if SPEECH_CPP
import Foundation

// Standalone executable with its own preferences domain. No mic, keyboard or clipboard.
@main struct EngineSwitchTests {
    @MainActor static func main() async throws {
        let prefs = UserDefaults.standard
        let key = RecognitionEngine.preference
        precondition(Bundle.main.bundleIdentifier == nil)
        let prior = prefs.object(forKey: key)
        defer { prefs.set(prior, forKey: key) }
        prefs.removeObject(forKey: key)
        let model = AppModel()
        precondition(model.recognitionEngine == .parakeet)
        await model.refresh()
        precondition(model.modelReady, model.modelStatus)
        model.phase = .recording
        model.selectEngine(.apple)
        precondition(model.recognitionEngine == .parakeet)
        model.phase = .idle
        model.installing = true
        model.selectEngine(.apple)
        precondition(model.recognitionEngine == .parakeet)
        model.installing = false
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        for engine in [RecognitionEngine.apple, .parakeet] {
            model.selectEngine(engine)
            precondition(!model.modelReady)
            precondition(RecognitionEngine.selected == engine && AppModel().recognitionEngine == engine)
            if engine == .apple, !(await SpeechService.readiness()).ready {
                try await SpeechService.install()
                await model.refresh()
            }
            for _ in 0..<500 {
                if model.modelReady { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            precondition(model.modelReady, model.modelStatus)
            let text = try await SpeechService.transcribe(file: file, vocabulary: [])
            precondition(!text.isEmpty)
            print("PASS", engine.rawValue, text)
        }
        model.selectEngine(.apple)
        model.selectEngine(.parakeet)
        try await Task.sleep(for: .milliseconds(500))
        precondition(model.recognitionEngine == .parakeet && model.modelReady)
        model.shutdown()
        await Parakeet.shared.shutdown()
        print("PASS: busy state, preferences, switching, model reload and rapid reselection")
    }
}
#endif
