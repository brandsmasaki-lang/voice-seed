import Foundation

enum KanaLayout {
    // Center, left, up, right, down.
    static let rows: [[[String]]] = [
        [["あ", "い", "う", "え", "お"], ["か", "き", "く", "け", "こ"], ["さ", "し", "す", "せ", "そ"]],
        [["た", "ち", "つ", "て", "と"], ["な", "に", "ぬ", "ね", "の"], ["は", "ひ", "ふ", "へ", "ほ"]],
        [["ま", "み", "む", "め", "も"], ["や", "（", "ゆ", "）", "よ"], ["ら", "り", "る", "れ", "ろ"]],
        [["゛゜小"], ["わ", "を", "ん", "ー", "〜"], ["、", "。", "？", "！", "…"]]
    ]
    static func index(dx: Double, dy: Double, threshold: Double = 14) -> Int {
        guard max(abs(dx), abs(dy)) >= threshold else { return 0 }
        if abs(dx) > abs(dy) { return dx < 0 ? 1 : 3 }
        return dy < 0 ? 2 : 4
    }
    static func alternate(_ character: Character) -> Character {
        let groups = ["あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "かが", "きぎ", "くぐ", "けげ", "こご",
                      "さざ", "しじ", "すず", "せぜ", "そぞ", "ただ", "ちぢ", "つっづ", "てで", "とど",
                      "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "やゃ", "ゆゅ", "よょ", "わゎ"]
        for group in groups {
            let values = Array(group)
            if let i = values.firstIndex(of: character) { return values[(i + 1) % values.count] }
        }
        return character
    }
}

/// Only the keyboard holds this index. It is never part of the shared snapshot or voice pipeline.
struct PhoneLexiconCandidates: Sendable {
    private var byReading: [String: [String]] = [:]

    init(_ pairs: [(String, String)] = []) {
        var seen: [String: Set<String>] = [:]
        for (input, text) in pairs {
            // UIKit also returns single names and common words without a replacement.
            guard input != text else { continue }
            let reading = input.trimmingCharacters(in: .whitespacesAndNewlines)
            let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reading.isEmpty, !word.isEmpty, reading != word,
                  reading.count <= 80, word.count <= 4096,
                  seen[reading, default: []].insert(word).inserted else { continue }
            byReading[reading, default: []].append(word)
        }
    }

    func candidates(for reading: String, after preferred: [String]) -> [String] {
        guard let words = byReading[reading] else { return preferred }
        let existing = Set(preferred)
        return preferred + words.filter { !existing.contains($0) }
    }
}
