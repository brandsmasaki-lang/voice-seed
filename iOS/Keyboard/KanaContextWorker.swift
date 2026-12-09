import Foundation

// One model per extension process. The UI always has dictionary candidates
// while this worker loads or evaluates the model.
actor KanaContextWorker {
    static let shared = KanaContextWorker()
    private var ranker: VSZenzRanker?
    private var failed = false

    func preferred(_ query: KanaContext) -> String? {
        guard !failed, !Task.isCancelled else { return nil }
        if ranker == nil {
            guard let path = Bundle.main.path(forResource: "zenz", ofType: "gguf"),
                  let loaded = VSZenzRanker(modelPath: path) else { failed = true; return nil }
            ranker = loaded
        }
        guard !Task.isCancelled else { return nil }
        return ranker?.preferred(forPrompt: query.prompt, candidates: query.words)
    }

    func releaseModel() { ranker = nil }
}
