import XCTest
@testable import VoiceSeedCore

final class PhoneRomajiTests: XCTestCase {
    func testPartialAndFinalReading() {
        for (source, reading) in [
            ("", ""), ("k", "k"), ("ka", "か"), ("kan", "かn"),
            ("kanj", "かんj"), ("kanji", "かんじ"), ("ny", "ny"), ("nya", "にゃ"),
            ("konn", "こん"), ("konni", "こんに"), ("konnichiha", "こんにちは"),
            ("konnyaku", "こんにゃく"), ("kon'ya", "こんや"), ("shin'you", "しんよう"), ("shinyou", "しにょう"),
            ("honno", "ほんの"), ("kannji", "かんじ"), ("san.", "さん。")
        ] {
            XCTAssertEqual(PhoneRomaji.convert(source), reading, source)
        }
        XCTAssertEqual(PhoneRomaji.convert("nihon", final: true), "にほん")
        XCTAssertEqual(PhoneRomaji.convert("nihonn", final: true), "にほん")
        XCTAssertEqual(PhoneRomaji.convert("sh", final: true), "sh")
    }

    func testKanaVariantsAndSymbols() {
        for (source, reading) in [
            ("GAKKOU", "がっこう"), ("kippu", "きっぷ"), ("matcha", "まっちゃ"),
            ("kitte", "きって"), ("zasshi", "ざっし"), ("byouin", "びょういん"),
            ("kyou,asita.", "きょう、あした。"), ("syashin", "しゃしん"),
            ("koenotane", "こえのたね"), ("sentaku", "せんたく"), ("kyo", "きょ"),
            ("xyaxtu", "ゃっ"), ("lyultsu", "ゅっ"), ("aiueo", "あいうえお"),
            ("pa-thi-", "ぱーてぃー"), ("fairu", "ふぁいる"), ("vaio", "ゔぁいお"),
            ("2026nen12gatsu", "2026ねん12がつ"), ("a😃i", "あ😃い")
        ] {
            XCTAssertEqual(PhoneRomaji.convert(source, final: true), reading, source)
        }
    }
}
