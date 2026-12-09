#if canImport(CryptoKit)
import Foundation
import XCTest
@testable import VoiceSeedCore

final class PhoneConversionMemoryTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var choices: URL { root.appendingPathComponent("KanaCandidateRanking/choices.plist") }
    private let words = ["洗濯", "選択"]

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    func testOnlyPromotesExistingChoicesForSameReading() throws {
        var store = PhoneConversionMemory(root: root)
        store.configure(learning: true, reset: 0, allowed: true)
        store.learn("選択", for: "せんたく")
        XCTAssertEqual(store.preferred(for: "せんたく", among: words), "選択")
        XCTAssertNil(store.preferred(for: "せん", among: words))
        XCTAssertNil(store.preferred(for: "せんたく", among: ["洗濯"]))
        let bytes = try Data(contentsOf: choices)
        for word in ["せんたく", "選択"] {
            XCTAssertNil(bytes.range(of: Data(word.utf8)))
            XCTAssertNil(bytes.range(of: try XCTUnwrap(word.data(using: .utf16BigEndian))))
        }
        var next = PhoneConversionMemory(root: root)
        next.configure(learning: true, reset: 0, allowed: true)
        XCTAssertEqual(next.preferred(for: "せんたく", among: words), "選択")
        next.learn("洗濯", for: "せんたく")
        XCTAssertEqual(next.preferred(for: "せんたく", among: words), "洗濯")
    }

    func testNoPermissionOrLearningOffAndResetNeverTouchesDictionary() throws {
        var store = PhoneConversionMemory(root: root)
        store.configure(learning: true, reset: 0, allowed: false)
        store.learn("選択", for: "せんたく")
        XCTAssertFalse(FileManager.default.fileExists(atPath: choices.path))
        store.configure(learning: true, reset: 0, allowed: true)
        store.learn("選択", for: "せんたく")
        let dictionary = root.appendingPathComponent("user-dictionary.json")
        try Data("辞書".utf8).write(to: dictionary)
        store.configure(learning: false, reset: 0, allowed: true)
        store.learn("洗濯", for: "せんたく")
        XCTAssertNil(store.preferred(for: "せんたく", among: words))
        store.configure(learning: true, reset: 0, allowed: true)
        XCTAssertEqual(store.preferred(for: "せんたく", among: words), "選択")
        store.configure(learning: true, reset: 0, allowed: false)
        XCTAssertNil(store.preferred(for: "せんたく", among: words))
        store.configure(learning: false, reset: 1, allowed: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: choices.path))
        XCTAssertEqual(try Data(contentsOf: dictionary), Data("辞書".utf8))
        store.configure(learning: true, reset: 1, allowed: true)
        XCTAssertNil(store.preferred(for: "せんたく", among: words))
    }

    func testLiteralReadingAndMixedInputAreNotRecorded() {
        var store = PhoneConversionMemory(root: root)
        store.configure(learning: true, reset: 0, allowed: true)
        store.learn("せんたく", for: "せんたく")
        store.learn("入力", for: "にゅうr")
        store.learn("番号", for: "1234")
        XCTAssertFalse(FileManager.default.fileExists(atPath: choices.path))
    }
}
#endif
