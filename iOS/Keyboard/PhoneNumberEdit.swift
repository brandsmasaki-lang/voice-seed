import Foundation

/// One reversible edit at the caret. Kept in memory for this field only.
struct PhoneNumberEdit {
    struct Context: Equatable {
        let document: String
        let focus: UUID
        let before: String
        let after: String

        init?(document: String, focus: UUID, before: String?, after: String?, selection: String?) {
            guard !document.isEmpty, selection?.isEmpty != false,
                  (before?.utf16.count ?? 0) <= 96, (after?.utf16.count ?? 0) <= 96 else { return nil }
            self.document = document
            self.focus = focus
            self.before = before ?? ""
            self.after = after ?? ""
        }
    }

    let context: Context
    let remove: String
    let insert: String

    /// Capture the expected result, never whatever the host happens to return later.
    static func undo(in original: Context, removing: String, inserting: String) -> Self? {
        guard removing != inserting, original.before.hasSuffix(removing),
              removing.count <= 32, inserting.count <= 32 else { return nil }
        let prefix = String(original.before.dropLast(removing.count))
        guard let expected = Context(document: original.document, focus: original.focus,
                                     before: prefix + inserting, after: original.after, selection: nil),
              expected.before.hasSuffix(inserting) else { return nil }
        return Self(context: expected, remove: inserting, insert: removing)
    }

    /// Never guess at the leading digits of a truncated host window. If the
    /// number fills that window, require the complete run typed on this keyboard.
    static func grouping(in context: Context, typedDigits: String) -> Self? {
        let digits = String(context.before.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
        guard (4...18).contains(digits.count), digits.first != "0" else { return nil }
        let prefix = context.before.dropLast(digits.count)
        func isContinuation(_ c: Character) -> Bool {
            c.isNumber || (c.isASCII && c.isLetter) || ".,，．_".contains(c)
        }
        guard prefix.isEmpty ? digits == typedDigits : !isContinuation(prefix.last!),
              context.after.first.map(isContinuation) != true else { return nil }
        // Keep the leading group in place. Only rewrite complete groups of three.
        let count = (digits.count - 1) / 3 * 3
        let tail = String(digits.suffix(count))
        var grouped = ""
        for (index, digit) in tail.enumerated() {
            if index.isMultiple(of: 3) { grouped.append(",") }
            grouped.append(digit)
        }
        guard undo(in: context, removing: tail, inserting: grouped) != nil else { return nil }
        return Self(context: context, remove: tail, insert: grouped)
    }
}
