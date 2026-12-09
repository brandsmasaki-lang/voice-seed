import Foundation
import KanaKanjiConverterModuleWithDefaultDictionary
import XCTest

final class UpdatedDictionaryTests: XCTestCase {
    @MainActor func testOfflineReadingsWithBothDictionaries() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent(".build/azoo-dictionary/Dictionary", isDirectory: true)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: directory.path),
                          "Run iOS/Scripts/prepare-azoo-dictionary.sh before the integration test.")
        let probes = [
            ("とうきょう", "東京"), ("しりょう", "資料"), ("ぎんこう", "銀行"), ("せんたく", "洗濯"),
            ("せんたく", "選択"), ("きしゃ", "記者"), ("きしゃ", "汽車"), ("かいぎ", "会議"),
            ("たいせつ", "大切"), ("おはよう", "おはよう"), ("にほんご", "日本語"), ("かんじ", "漢字"),
            ("あしたのよてい", "明日の予定"), ("へんかん", "変換"), ("おつかれさまです", "お疲れ様です")
        ]
        let temp = FileManager.default.temporaryDirectory
        for (name, converter) in [("bundled", KanaKanjiConverter.withDefaultDictionary()),
                                  ("v3.1.3-beta.1", KanaKanjiConverter(dictionaryURL: directory))] {
            for (reading, expected) in probes {
                converter.stopComposition()
                var input = ComposingText()
                input.insertAtCursorPosition(reading, inputStyle: .direct)
                let result = converter.requestCandidates(input, options: .init(
                    N_best: 8, requireJapanesePrediction: true, requireEnglishPrediction: false,
                    keyboardLanguage: .ja_JP, englishCandidateInRoman2KanaInput: false,
                    fullWidthRomanCandidate: false, halfWidthKanaCandidate: false,
                    learningType: .nothing, maxMemoryCount: 0, shouldResetMemory: false,
                    memoryDirectoryURL: temp, sharedContainerURL: temp,
                    textReplacer: .withDefaultEmojiDictionary(),
                    specialCandidateProviders: KanaKanjiConverter.defaultSpecialCandidateProviders,
                    metadata: .init(versionString: "VoiceSeed dictionary test")))
                let candidates = result.mainResults.map(\.text)
                XCTAssertTrue(candidates.prefix(8).contains(expected), "\(name), \(reading), \(candidates)")
            }
        }
    }
}
