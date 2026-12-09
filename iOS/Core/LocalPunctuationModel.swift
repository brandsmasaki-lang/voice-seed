import Foundation

/// A character n-gram boundary classifier. The binary models may emit a comma
/// inside the utterance or a period at its end. Nothing can rewrite the input.
enum LocalPunctuationModel {
    // BEGIN TRAINED WEIGHTS
    // 24805 unique synthetic sentences. Scores are posterior probabilities × 1000.
    private static let comma: [String: Int] = [
        "^そこで": 993,
        "^そのため": 993,
        "^それから": 993,
        "^それでは": 993,
        "^ただし": 993,
        "^たとえば": 993,
        "^ちなみに": 993,
        "^つまり": 993,
        "^ところで": 993,
        "^まず": 993,
        "^一方で": 993,
        "^例えば": 993,
        "^実は": 993,
        "^念のため": 993,
        "^最後に": 993,
        "^次に": 986,
        "あとで": 993,
        "あれば": 990,
        "いので": 993,
        "きれば": 993,
        "ければ": 996,
        "したが": 993,
        "したら": 990,
        "すので": 996,
        "たので": 997,
        "ついては": 999,
        "てから": 993,
        "できたら": 993,
        "ですが": 996,
        "ときは": 993,
        "なので": 990,
        "るので": 996,
    ]
    private static let period: [String: Int] = [
        "ください": 1000,
        "でした": 996,
        "でしたね": 990,
        "です": 995,
        "ですね": 990,
        "ですよ": 990,
        "ました": 999,
        "ましょう": 993,
        "ます": 1000,
        "ますね": 993,
        "ますよ": 993,
        "ません": 996,
    ]
    // END TRAINED WEIGHTS

    private static let protectedText = try! NSRegularExpression(pattern:
        #"(?:[a-zA-Z][a-zA-Z0-9+.\-]*://|www\.|[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}/|[@#＠＃])[^\s、。！？「」『』]*|「[^」]*」?|『[^』]*』?|【[^】]*】?|“[^”]*”?|"[^"]*"?|`[^`]*`?"#)

    static func refine(_ text: String) -> String { refine(text, preserving: []) }

    static func refine(_ text: String, preserving terms: Set<String>) -> String {
        let chars = Array(text)
        guard chars.count >= 3 else { return text }
        var insertions: [(offset: Int, mark: Character)] = []
        var start = 0
        var lastComma = -4
        for i in chars.indices {
            let c = chars[i]
            if c.isNewline || "。？！!?".contains(c) { start = i + 1; lastComma = -4; continue }
            if "、，,".contains(c) { lastComma = i + 1; continue }
            guard let scalar = c.unicodeScalars.first, (0x3041...0x3096).contains(scalar.value) else { continue }
            let boundary = i + 1
            let final = boundary == chars.count
            if !final {
                // Leave names, numeric expressions, spaces and adjacent
                // punctuation alone. Suppress closely spaced commas.
                guard let next = chars[boundary].unicodeScalars.first,
                      next.properties.isIdeographic || (0x30A1...0x30FA).contains(next.value),
                      boundary - lastComma >= 4 else { continue }
            }
            let size = min(6, boundary - start)
            guard size >= (final ? 3 : 2) else { continue }
            let weights = final ? period : comma
            var confidence = 0
            if !final, boundary - start <= 6 {
                confidence = weights["^" + String(chars[start..<boundary])] ?? 0
            }
            for n in 2...size {
                if let score = weights[String(chars[(boundary - n)..<boundary])] {
                    confidence = max(confidence, score)
                }
            }
            if confidence >= 985 {
                insertions.append((boundary, final ? "。" : "、"))
                lastComma = boundary
            }
        }
        guard !insertions.isEmpty else { return text }

        // Protect quoted text, links and registered spellings even if a phrase
        // inside one has exactly the form of a confident grammatical boundary.
        var blocked = [Bool](repeating: false, count: chars.count + 1)
        var previousEnd = text.startIndex
        var previousOffset = 0
        for match in protectedText.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let lower = previousOffset + text.distance(from: previousEnd, to: range.lowerBound)
            let upper = lower + text[range].count
            for i in lower..<upper { blocked[i + 1] = true }
            previousEnd = range.upperBound
            previousOffset = upper
        }
        if !terms.isEmpty {
            // Only compare terms that start at the current grapheme. Avoid a
            // separate full document search for each registered spelling.
            let indexed = Dictionary(grouping: terms.filter { !$0.isEmpty }, by: { $0.first! })
            for i in chars.indices {
                guard let candidates = indexed[chars[i]] else { continue }
                for term in candidates where chars[i...].starts(with: term) {
                    for j in i..<(i + term.count) { blocked[j + 1] = true }
                }
            }
        }
        var output = ""
        var previous = 0
        for item in insertions where !blocked[item.offset] {
            output.append(contentsOf: chars[previous..<item.offset])
            output.append(item.mark)
            previous = item.offset
        }
        output.append(contentsOf: chars[previous...])
        return output
    }
}
