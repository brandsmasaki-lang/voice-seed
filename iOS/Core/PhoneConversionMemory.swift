#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// Ranks an existing kana candidate. A remembered choice can never insert a new
/// word by itself. This file lives in the extension, outside the shared dictionary.
struct PhoneConversionMemory {
    private struct Choice: Codable {
        let reading: Data
        let candidate: Data
    }
    private struct Memory: Codable {
        let generation: Int
        var choices: [Choice] = []
    }

    private let directory: URL?
    private var memory: Memory?
    private var file: URL? { directory?.appendingPathComponent("choices.plist") }

    init(root: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first) {
        directory = root?.appendingPathComponent("KanaCandidateRanking", isDirectory: true)
    }

    mutating func configure(learning: Bool, reset: Int, allowed: Bool) {
        memory = nil
        guard allowed, let file else { return }
        // The containing app only shares the reset generation, never the choices.
        if let data = try? Data(contentsOf: file),
           let saved = try? PropertyListDecoder().decode(Memory.self, from: data) {
            guard saved.generation <= reset else { return }
            if saved.generation == reset {
                if learning { memory = saved }
                return
            }
            try? FileManager.default.removeItem(at: file)
        }
        if learning { memory = Memory(generation: reset) }
    }

    private func digest(_ value: String) -> Data {
        Data(SHA256.hash(data: Data(value.utf8)))
    }

    func preferred(for reading: String, among candidates: [String]) -> String? {
        guard let memory, !memory.choices.isEmpty else { return nil }
        let key = digest(reading)
        guard let choice = memory.choices.first(where: { $0.reading == key }) else { return nil }
        return candidates.first { digest($0) == choice.candidate }
    }

    mutating func learn(_ text: String, for reading: String) {
        guard var current = memory, var directory, let file, !text.isEmpty, text != reading,
              (1...32).contains(reading.count), text.count <= 48,
              reading.unicodeScalars.allSatisfy({ (0x3041...0x3096).contains($0.value) || $0 == "ー" }) else { return }
        let key = digest(reading)
        let choice = Choice(reading: key, candidate: digest(text))
        if current.choices.first(where: { $0.reading == key })?.candidate == choice.candidate { return }
        current.choices.removeAll { $0.reading == key }
        current.choices.insert(choice, at: 0)
        if current.choices.count > 256 { current.choices.removeLast() }
        memory = current
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try directory.setResourceValues(flags)
            var options: Data.WritingOptions = .atomic
            #if os(iOS)
            options.insert(.completeFileProtection)
            #endif
            try PropertyListEncoder().encode(current).write(to: file, options: options)
        } catch {
            // The keyboard must stay usable when storage is locked or full.
        }
    }
}
#endif
