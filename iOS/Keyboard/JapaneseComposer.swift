import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary

@MainActor final class JapaneseComposer {
    private lazy var converter: KanaKanjiConverter = {
        guard let url = Bundle.main.url(forResource: "Dictionary", withExtension: nil),
              FileManager.default.fileExists(atPath: url.appendingPathComponent("mm.binary").path)
        else { return .withDefaultDictionary() }
        return KanaKanjiConverter(dictionaryURL: url)
    }()
    private(set) var contextWords: [String] = []

    func promote(_ word: String, for query: KanaContext) -> Bool {
        guard reading == query.reading, contextWords == query.words, contextWords.contains(word),
              let index = candidates.firstIndex(of: word), index > 0 else { return false }
        candidates.remove(at: index)
        candidates.insert(word, at: 0)
        return true
    }
    private(set) var reading = ""
    private(set) var candidates: [String] = []
    var convertsReading = true
    var appDictionary: [DictionaryEntry] = []
    private var phoneLexicon = PhoneLexiconCandidates()
    private var phoneMemory = PhoneConversionMemory()
    private var learnable = Set<String>()
    private var predictionsEnabled = false
    private var learningEnabled = false
    private var learningReset: Int?
    private var learningAllowed = false

    @discardableResult
    func configurePhone(predictions: Bool, learning: Bool, reset: Int, allowed: Bool) -> Bool {
        guard predictionsEnabled != predictions || learningEnabled != learning ||
                learningReset != reset || learningAllowed != allowed else { return false }
        predictionsEnabled = predictions
        learningEnabled = learning
        learningReset = reset
        learningAllowed = allowed
        phoneMemory.configure(learning: learning, reset: reset, allowed: allowed)
        learnable.removeAll()
        guard !reading.isEmpty, convertsReading else { return false }
        refresh()
        return true
    }

    func learnSelection(_ text: String) {
        guard learningEnabled, learningAllowed, convertsReading, learnable.contains(text) else { return }
        phoneMemory.learn(text, for: reading)
    }

    func setPhoneLexicon(_ lexicon: PhoneLexiconCandidates) {
        phoneLexicon = lexicon
        if !reading.isEmpty && convertsReading { refresh() }
    }
    var isEmpty: Bool { reading.isEmpty }

    func append(_ text: String) { reading += text; refresh() }
    func replaceLast(_ text: String) {
        if !reading.isEmpty { reading.removeLast() }
        reading += text; refresh()
    }
    func removeLast(_ count: Int) { reading = String(reading.dropLast(min(count, reading.count))); refresh() }
    func delete() { if !reading.isEmpty { reading.removeLast() }; refresh() }
    func alternateLast() {
        guard let last = reading.last else { return }
        reading.removeLast(); reading.append(KanaLayout.alternate(last)); refresh()
    }
    func clear() { reading = ""; candidates = []; learnable.removeAll(); contextWords = [] }
    private func refresh() {
        contextWords = []
        learnable.removeAll()
        // A punctuation tap can immediately be followed by another tap on the
        // same key. Don't load or run the dictionary for a string of marks.
        let punctuationOnly = reading.allSatisfy { "、。？！…".contains($0) }
        candidates = convertsReading && !punctuationOnly ? conversions(for: reading, composing: true) : []
    }

    func conversions(for reading: String, composing: Bool = false) -> [String] {
        guard !reading.isEmpty else { return [] }
        guard reading.count <= 80 else { return [reading] }
        var input = ComposingText()
        input.insertAtCursorPosition(reading, inputStyle: .direct)
        let temporary = FileManager.default.temporaryDirectory
        // Never extend a word being reconverted in an existing sentence.
        let predict = composing && predictionsEnabled && reading.last?.isKanaForPrediction == true
        let result = converter.requestCandidates(input, options: .init(
            N_best: 8, requireJapanesePrediction: predict, requireEnglishPrediction: false,
            keyboardLanguage: .ja_JP, englishCandidateInRoman2KanaInput: false,
            fullWidthRomanCandidate: false, halfWidthKanaCandidate: false,
            learningType: .nothing, maxMemoryCount: 0, shouldResetMemory: false,
            memoryDirectoryURL: temporary, sharedContainerURL: temporary,
            textReplacer: .withDefaultEmojiDictionary(),
            specialCandidateProviders: KanaKanjiConverter.defaultSpecialCandidateProviders,
            metadata: .init(versionString: "オトナの音声入力 こえのたね")))
        let appChoices = appDictionary.filter { !$0.isVocabulary && $0.heard == reading }.map(\.written)
        let personal = phoneLexicon.candidates(for: reading, after: appChoices)
        var converted = result.mainResults.map(\.text)
        if composing && learningEnabled && learningAllowed {
            learnable = Set(result.mainResults.filter { $0.isLearningTarget && $0.rubyCount >= reading.count }.map(\.text))
            learnable.subtract(personal)
            if let chosen = phoneMemory.preferred(for: reading, among: converted) {
                converted.insert(chosen, at: 0)
            }
        }
        if composing && personal.isEmpty && (2...16).contains(reading.count) &&
            !(learningEnabled && learningAllowed && phoneMemory.preferred(for: reading, among: converted) != nil),
           let kana = reading.applyingTransform(.hiraganaToKatakana, reverse: false) {
            var unique = Set<String>()
            // Exclude predictive suffixes, spelling corrections and literal kana.
            var exact: [String] = []
            for item in result.mainResults {
                guard item.data.map(\.ruby).joined() == kana,
                      item.text.unicodeScalars.contains(where: { $0.properties.isIdeographic }),
                      unique.insert(item.text).inserted else { continue }
                exact.append(item.text)
                if exact.count == 8 { break }
            }
            contextWords = exact
        }
        var seen = Set<String>()
        return (personal + converted + [reading, reading.applyingTransform(.hiraganaToKatakana, reverse: false) ?? reading])
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

private extension Character {
    var isKanaForPrediction: Bool { ("ぁ"..."ゖ").contains(self) || self == "ー" }
}
