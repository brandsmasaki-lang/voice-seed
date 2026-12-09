import Foundation

/// A short, transient conversion request. Only kana in the marked range is
/// converted. The model may promote, but never supply or commit, a word.
struct KanaContext: Equatable, Sendable {
    let reading: String
    let prompt: String
    let words: [String]

    init?(reading: String, before: String, after: String, words: [String]) {
        guard (2...16).contains(reading.count), (2...8).contains(words.count),
              reading.allSatisfy({ ("ぁ"..."ゖ").contains($0) || $0 == "ー" }),
              let kana = reading.applyingTransform(.hiraganaToKatakana, reverse: false) else { return nil }
        let left = before.suffix(32).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        let right = after.prefix(12).prefix { !$0.isNewline }
        guard !left.isEmpty || !right.isEmpty else { return nil }
        func clean(_ text: Substring) -> String {
            String(text.unicodeScalars.filter { !(0xEE00...0xEE0F).contains($0.value) && $0.value >= 32 })
                .replacingOccurrences(of: " ", with: "　")
        }
        let lhs = clean(left), rhs = clean(right)
        guard !lhs.isEmpty || !rhs.isEmpty else { return nil }
        self.prompt = (lhs.isEmpty ? "" : "\u{EE02}" + lhs)
            + (rhs.isEmpty ? "" : "\u{EE07}" + rhs) + "\u{EE00}" + kana + "\u{EE01}"
        self.reading = reading
        self.words = words
    }
}
