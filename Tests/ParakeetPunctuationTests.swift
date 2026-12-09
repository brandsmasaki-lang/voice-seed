import Foundation

@main struct ParakeetPunctuationTests {
    static func main() {
        precondition(!ParakeetPunctuation.shouldCommit(samples: 32_000, silence: 3_520))
        precondition(!ParakeetPunctuation.shouldCommit(samples: 45_000, silence: 15_680))
        precondition(ParakeetPunctuation.shouldCommit(samples: 45_000, silence: 16_000))
        precondition(!ParakeetPunctuation.shouldCommit(samples: 240_000, silence: 7_680))
        precondition(ParakeetPunctuation.shouldCommit(samples: 240_000, silence: 8_000))
        precondition(ParakeetPunctuation.shouldCommit(samples: 400_000, silence: 0))
        for (raw, expected) in [
            ("特に最初の。音を。落とさなくなった。", "特に最初の音を落とさなくなった。"),
            ("iPhone。の音声入力を。　改善します。", "iPhoneの音声入力を改善します。"),
            ("AIの。精度を。あげたいです。", "AIの精度をあげたいです。"),
            ("ボタンは。押した瞬間に振動が。発生します。", "ボタンは押した瞬間に振動が発生します。"),
            ("句読点が。ばっかり", "句読点がばっかり"),
            ("本当に句点。が多いね。", "本当に句点が多いね。"),
            ("一つ一つしっかりと。実装して", "一つ一つしっかりと実装して"),
            ("今日は雨なので。　傘。を持っていきます。", "今日は雨なので傘を持っていきます。"),
            ("資料。について話します。句読点。が多い。", "資料について話します。句読点が多い。")
        ] {
            precondition(ParakeetPunctuation.repair(raw) == expected, raw)
            precondition(ParakeetPunctuation.repair(expected) == expected, expected)
        }

        for raw in [
            "", "。", "句点。", "失礼ですが。確認してもらえますか？", "行きますが。何か？",
            "どうしたの。次は午後です。", "大切なもの。明日届けます。", "資料を。ではまた。",
            "良いお年を。来年もよろしくお願いします。", "よい週末を。また来週。",
            "資料を。\n送ります。", "最初の。\r\n音です。", "「最初の。音を。確認」", "『iPhone。の設定』",
            "https://example.org/path。の設定", "example.org。の設定", "info@example.org。の設定",
            "準備ができました。資料を送ります。", "今日は快晴です。\nあすは雨です。",
            "明日です。午後に伺います。", "見ました。がんばります。", "了解。はじめます。",
            "今日は休みなので。ではまた。", "今日は休みなので。", "しっかりと。\n実装します。", "句点。 \r\nが多い。",
            "言いました。「句読点が。ばっかり。」", "『句点。が多い』と書いた。",
            "「なので。」と話す。", "https://example.com/句点。が多い。", "句点。https://example.org",
            "連絡先は info@example.org。次は午後。", "「句点。が多い」本当に句点。"
        ] {
            precondition(ParakeetPunctuation.repair(raw) == raw, raw)
        }
        var transcript = TranscriptBuffer(paragraphPause: 1.2)
        transcript.update(start: 0, end: 2, text: "本当に句点。", isFinal: true)
        transcript.update(start: 2.65, end: 4, text: "が多いね。", isFinal: true)
        precondition(ParakeetPunctuation.repair(transcript.finalText) == "本当に句点が多いね。")
        transcript.update(start: 4.1, end: 5, text: "今日の予定。", isFinal: true)
        transcript.update(start: 6.5, end: 8, text: "について話します。", isFinal: true)
        precondition(ParakeetPunctuation.repair(transcript.finalText).hasSuffix("今日の予定。\nについて話します。"))
        print("PASS: Parakeet phrase breaks, quoted text and paragraph pauses")
    }
}
