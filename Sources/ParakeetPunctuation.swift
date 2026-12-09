#if SPEECH_CPP
import Foundation

/// Only for the Parakeet transcript, before dictionary substitution.
/// A pause is not enough evidence to remove a stop. Require a grammatical
/// continuation on the same line, and never rewrite a quoted example or URL.
enum ParakeetPunctuation {
    /// 16 kHz mono. Keep short hesitations in context, but bound the decoding
    /// cost on long utterances. Ending a recording always flushes immediately.
    static func shouldCommit(samples: Int, silence: Int) -> Bool {
        let rate = 16_000
        let pause = samples >= 15 * rate ? rate / 2 : rate
        return samples >= 25 * rate || silence >= pause
    }

    private static let boundaries = try! NSRegularExpression(pattern:
        #"(?:(?<![a-zA-Z0-9.\-])(?:[a-zA-Z][a-zA-Z0-9+.\-]*://|www\.|[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}(?:/|(?=。)))|[@＠#＃])[^\s、。！？「」『』]*。?|「[^」]*」?|『[^』]*』?|【[^】]*】?|“[^”]*”?|"[^"]*"?|`[^`]*`?|(。[ \t　]*)"#)

    static func repair(_ text: String) -> String {
        guard text.contains("。") else { return text }
        var result = ""
        var start = text.startIndex
        for match in boundaries.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let stop = Range(match.range(at: 1), in: text),
                  stop.lowerBound > start, stop.upperBound < text.endIndex,
                  shouldJoin(text[start..<stop.lowerBound], text[stop.upperBound...]) else { continue }
            result += text[start..<stop.lowerBound]
            start = stop.upperBound
        }
        guard start != text.startIndex else { return text }
        result += text[start...]
        return result
    }

    private static func shouldJoin(_ left: Substring, _ right: Substring) -> Bool {
        guard let last = left.last, let first = right.first,
              isJapanese(first) else { return false }
        let before = left.suffix(12)
        let after = right.prefix(10)
        if ["ですが", "ますが", "ましたが", "でしたが"].contains(where: before.hasSuffix) {
            return false
        }
        if ["ではまた", "それでは", "ところで", "さて、", "ただし", "でも、"].contains(where: after.hasPrefix) {
            return false
        }
        if before.hasSuffix("ので") || before.hasSuffix("しっかりと") { return true }
        // A noun followed by の or を is usually still part of the phrase.
        // Requiring the noun avoids conversational endings like 「どうしたの。」.
        if (last == "の" || last == "を"), let noun = before.dropLast().last, isNounEnd(noun) {
            if last == "の" { return isNounCharacter(first) }
            // Conventional standalone wishes also end with を.
            return !["お年を", "週末を", "一日を", "幸運を", "健闘を"].contains(where: before.hasSuffix)
        }
        if (last == "が" || last == "は"), let noun = before.dropLast().last,
           isNounEnd(noun), isNounCharacter(first) { return true }
        if last == "が" && (after.hasPrefix("ばっかり") || after.hasPrefix("ばかり")) { return true }
        // Limit isolated particles to noun-like neighbors. This avoids joining
        // e.g. 「終わりました。がんばります」 or 「明日。はじめます」.
        guard let next = after.dropFirst().first else { return false }
        if first == "の" && isNounEnd(last) && isNounCharacter(next) { return true }
        guard isNounCharacter(last) else { return false }
        if "がをにはへ".contains(first) && isNounCharacter(next) { return true }
        return ["について", "がある", "があります", "がない"].contains(where: after.hasPrefix)
    }

    private static func isNounEnd(_ c: Character) -> Bool {
        isNounCharacter(c) || (c.isASCII && (c.isLetter || c.isNumber))
    }

    private static func isNounCharacter(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first else { return false }
        return scalar.properties.isIdeographic || (0x30A1...0x30FA).contains(scalar.value)
    }

    private static func isJapanese(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first else { return false }
        return isNounCharacter(c) || (0x3041...0x3096).contains(scalar.value)
    }
}
#endif
