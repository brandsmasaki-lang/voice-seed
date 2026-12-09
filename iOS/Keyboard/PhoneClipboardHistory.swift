import UIKit

/// Owned by one keyboard controller. Nothing here goes to disk or the App Group.
@MainActor final class PhoneClipboardHistory {
    private struct Entry: Equatable {
        let text: String
        var pasted: Bool
        var copied: Bool
    }

    private var entries: [Entry] = []
    var items: [String] { entries.map(\.text) }
    private var pasteEnabled = false
    private var copyEnabled = false
    private var resetGeneration: Int?
    private var observedChange: Int?
    private var reading = false
    private static let privateTypes = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]

    /// Only call once settings are available. The first safe observation establishes
    /// a baseline: opting in never imports the contents already on the clipboard.
    @discardableResult
    func refresh(paste: Bool, copy: Bool, reset: Int, allowed: Bool, canRead: () -> Bool) -> Bool {
        guard allowed else { return revokeAccess() }
        let before = entries
        if resetGeneration != reset {
            clear()
            resetGeneration = reset
        }
        if paste != pasteEnabled || copy != copyEnabled {
            if copy != copyEnabled { observedChange = nil }
            pasteEnabled = paste
            copyEnabled = copy
            for i in entries.indices {
                if !paste { entries[i].pasted = false }
                if !copy { entries[i].copied = false }
            }
            entries.removeAll { !$0.pasted && !$0.copied }
        }
        guard copyEnabled, !reading, canRead() else { return entries != before }
        let board = UIPasteboard.general
        let count = board.changeCount
        let previous = observedChange
        // Stamp before requesting text. A denial or a non-text copy is never retried
        // by the refresh timer until the clipboard actually changes again.
        observedChange = count
        guard let previous, count != previous, board.hasStrings,
              !board.contains(pasteboardTypes: Self.privateTypes) else { return entries != before }
        reading = true
        defer { reading = false }
        guard let text = board.string, canRead(), copyEnabled, observedChange == count,
              board.changeCount == count else { return entries != before }
        record(text, pasted: false, copied: true)
        return entries != before
    }

    /// Reuse the string that the user explicitly pasted. Never read it a second time.
    @discardableResult
    func recordPaste(_ text: String) -> Bool {
        guard pasteEnabled else { return false }
        let board = UIPasteboard.general
        if copyEnabled { observedChange = board.changeCount }
        guard !board.contains(pasteboardTypes: Self.privateTypes) else { return false }
        let before = entries
        record(text, pasted: true, copied: false)
        return entries != before
    }

    private func record(_ text: String, pasted: Bool, copied: Bool) {
        guard !text.isEmpty, text.utf8.count <= 8_192 else { return }
        let old = entries.first { $0.text == text }
        entries.removeAll { $0.text == text }
        entries.insert(Entry(text: text, pasted: pasted || old?.pasted == true,
                             copied: copied || old?.copied == true), at: 0)
        if entries.count > 10 { entries.removeLast() }
    }

    func remove(_ text: String) {
        entries.removeAll { $0.text == text }
    }

    func clear() {
        entries.removeAll()
        observedChange = nil
    }

    @discardableResult
    func revokeAccess() -> Bool {
        let hadEntries = !entries.isEmpty
        clear()
        pasteEnabled = false
        copyEnabled = false
        return hadEntries
    }
}
