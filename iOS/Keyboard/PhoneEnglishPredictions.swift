import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// An English completion never deletes text. Only the unfinished word is
/// passed to the local checker, and only the untyped suffix may be inserted.
struct PhoneEnglishPredictions {
    let context: PhoneNumberEdit.Context
    let prefix: String
    let candidates: [String]

    #if canImport(UIKit)
    @MainActor private static let checker = UITextChecker()
    @MainActor private static let language = UITextChecker.availableLanguages.first {
        $0 == "en" || $0.hasPrefix("en_") || $0.hasPrefix("en-")
    }

    @MainActor init?(context: PhoneNumberEdit.Context) {
        self.init(context: context) { prefix in
            guard let language = Self.language else { return [] }
            let range = NSRange(prefix.startIndex..., in: prefix)
            return Self.checker.completions(forPartialWordRange: range, in: prefix, language: language) ?? []
        }
    }
    #endif

    init?(context: PhoneNumberEdit.Context, completions: (String) -> [String]) {
        func letter(_ c: Character) -> Bool { c.isASCII && c.isLetter }
        func joinsWord(_ c: Character) -> Bool { letter(c) || c.isNumber || "_'’".contains(c) }

        let prefix = String(context.before.reversed().prefix(while: letter).reversed())
        let preceding = context.before.dropLast(prefix.count)
        guard (2...32).contains(prefix.count),
              !preceding.hasSuffix("@"), !preceding.hasSuffix("#"),
              !preceding.hasSuffix("/"), !preceding.hasSuffix("."),
              preceding.last.map(joinsWord) != true,
              context.after.first.map(joinsWord) != true else { return nil }

        let lookup = prefix.lowercased()
        let uppercase = prefix == prefix.uppercased()
        var seen: Set<String> = []
        var words: [String] = []
        for word in completions(lookup) {
            guard word.count > prefix.count, word.count <= 48, word.allSatisfy(letter),
                  word.lowercased().hasPrefix(lookup), seen.insert(word.lowercased()).inserted else { continue }
            let tail = word.dropFirst(prefix.count)
            words.append(prefix + (uppercase ? tail.uppercased() : String(tail)))
            if words.count == 3 { break }
        }
        guard !words.isEmpty else { return nil }
        self.context = context
        self.prefix = prefix
        self.candidates = words
    }

    func suffix(for candidate: String, in current: PhoneNumberEdit.Context?) -> String? {
        guard current == context, candidates.contains(candidate) else { return nil }
        return String(candidate.dropFirst(prefix.count))
    }
}
