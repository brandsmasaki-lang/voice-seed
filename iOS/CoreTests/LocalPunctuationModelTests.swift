import XCTest
@testable import VoiceSeedCore

final class LocalPunctuationModelTests: XCTestCase {
    func testNovelTexts() {
        let examples = [
            ("まず駅前の地図を開きます", "まず、駅前の地図を開きます。"),
            ("それでは港まで歩きましょう", "それでは、港まで歩きましょう。"),
            ("来月の旅行については家族と相談します", "来月の旅行については、家族と相談します。"),
            ("今日の試合は中止ですが明日は練習します", "今日の試合は中止ですが、明日は練習します。"),
            ("念のため鍵を預けてください", "念のため、鍵を預けてください。"),
            ("窓口が混んでいたので電車を一本見送りました", "窓口が混んでいたので、電車を一本見送りました。"),
            ("天気が悪いのでバスに乗ります", "天気が悪いので、バスに乗ります。"),
            ("明日は雨なので傘を持っていきます", "明日は雨なので、傘を持っていきます。")
        ]
        for (input, expected) in examples {
            XCTAssertEqual(LocalPunctuationModel.refine(input), expected)
            XCTAssertEqual(LocalPunctuationModel.refine(expected), expected)
        }
    }

    func testNoInternalPeriodsOrGuessedQuestions() {
        for input in [
            "今のMac版がちょっと怪しかったり句読点がばっかりになったりはしてるけどね",
            "句読点が。ばっかりになったり", "来られますか", "いけるかな？", "大丈夫だよね",
            "一度準備しますそれから資料を開く", "こちらにもありますがどうですか", "そろそろ行きますか？",
            "会議は明日ですかそれとも明後日ですか", "できる？できない？", "どうかな", "  です\n", ""
        ] {
            XCTAssertEqual(LocalPunctuationModel.refine(input), input)
        }
    }

    func testProtectedSpans() {
        for input in ["https://example.co.jp/天気が悪いので明日です", "info@example.org",
                      "例「まず予定を確認します」『天気が悪いので電車』", "【それでは会議】", "なお美", "こえのたね",
                      "12,345.67円 2026/03/21 11:49", "DaI・A社・iPhone 16 Pro", "＠雨なので東京です",
                      "「未完の引用ですが明日です", "日本語.abc"] {
            XCTAssertEqual(LocalPunctuationModel.refine(input), input)
        }
        let name = "まず京都"
        XCTAssertEqual(LocalPunctuationModel.refine(name + "で下車します", preserving: [name, ""]), name + "で下車します。")
        XCTAssertEqual(LocalPunctuationModel.refine("「天気が悪いので大阪」ですが札幌です"), "「天気が悪いので大阪」ですが、札幌です。")
    }

    func testNoMutationsOfOriginalBytes() {
        for fragment in ["a\u{301}", "👨‍👩‍👧‍👧", " ", "a\r\n", "た\u{3099}", "🇯🇵", "123.４", "私たち", "？!", "。"] {
            let input = fragment + "雨なので駅まで歩きます"
            let expected = fragment + "雨なので、駅まで歩きます。"
            XCTAssertEqual(Array(LocalPunctuationModel.refine(input).utf8), Array(expected.utf8))
        }
    }
}
