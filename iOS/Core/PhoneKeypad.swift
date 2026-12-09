import Foundation

// Keep decoding the layout preference saved by earlier builds.
enum PhoneKeyboardLayout: String, Codable, Sendable { case standard, keypad }

enum PhoneKeypad {
    // Tap, then flick left, up, right or down. Short groups omit unused directions.
    static let latinRows = [
        ["@#/&_", "abc", "def"],
        ["ghi", "jkl", "mno"],
        ["pqrs", "tuv", "wxyz"],
        ["*-+=", "'\"()", ".,?!"]
    ]
    static let numberRows = [
        ["1☆♪→", "2¥$€", "3%°#"],
        ["4○*・", "5+×÷", "6<=>"],
        ["7「」:", "8〒々〆", "9^|\\"],
        ["()[]", "0〜…@", ".,-/"]
    ]
}

/// Reparse the current composition so deleting a key can reopen "ん" or "っ".
struct PhoneRomaji {
    private static let kana: [String: String] = {
        var table = [
            "shi": "し", "chi": "ち", "tsu": "つ", "fu": "ふ", "ji": "じ",
            "ya": "や", "yu": "ゆ", "yo": "よ", "ye": "いぇ",
            "wa": "わ", "wi": "うぃ", "we": "うぇ", "wo": "を", "wu": "う",
            "xtsu": "っ", "ltsu": "っ", "xtu": "っ", "ltu": "っ", "xn": "ん",
            "xwa": "ゎ", "lwa": "ゎ", "xka": "ゕ", "lka": "ゕ", "xke": "ゖ", "lke": "ゖ",
            "tsa": "つぁ", "tsi": "つぃ", "tse": "つぇ", "tso": "つぉ",
            "twa": "とぁ", "twi": "とぃ", "twu": "とぅ", "twe": "とぇ", "two": "とぉ",
            "dwa": "どぁ", "dwi": "どぃ", "dwu": "どぅ", "dwe": "どぇ", "dwo": "どぉ",
            "-": "ー", ",": "、", ".": "。"
        ]
        for (prefix, row) in [
            "": "あいうえお", "k": "かきくけこ", "s": "さしすせそ", "t": "たちつてと",
            "n": "なにぬねの", "h": "はひふへほ", "m": "まみむめも", "r": "らりるれろ",
            "g": "がぎぐげご", "z": "ざじずぜぞ", "d": "だぢづでど", "b": "ばびぶべぼ",
            "p": "ぱぴぷぺぽ", "x": "ぁぃぅぇぉ", "l": "ぁぃぅぇぉ", "c": "かしくせこ"
        ] {
            for (vowel, syllable) in zip("aiueo", row) {
                table[prefix + String(vowel)] = String(syllable)
            }
        }
        for (prefix, base) in [
            "ky": "き", "gy": "ぎ", "sy": "し", "sh": "し", "zy": "じ", "jy": "じ", "j": "じ",
            "ty": "ち", "ch": "ち", "cy": "ち", "dy": "ぢ", "ny": "に", "hy": "ひ", "by": "び",
            "py": "ぴ", "my": "み", "ry": "り", "xy": "", "ly": "", "fy": "ふ", "vy": "ゔ",
            "th": "て", "dh": "で"
        ] {
            for (vowel, small) in zip("aiueo", "ゃぃゅぇょ") {
                let key = prefix + String(vowel)
                if table[key] == nil { table[key] = base + String(small) }
            }
        }
        for (prefix, base) in ["f": "ふ", "v": "ゔ", "wh": "う", "kw": "く", "gw": "ぐ", "q": "く"] {
            for (vowel, small) in zip("aiueo", "ぁぃぅぇぉ") {
                table[prefix + String(vowel)] = vowel == "u" ? base : base + String(small)
            }
        }
        return table
    }()

    static func convert(_ raw: String, final: Bool = false) -> String {
        let keys = Array(raw.lowercased())
        var result = ""
        var i = 0
        while i < keys.count {
            let key = keys[i]
            let next = i + 1 < keys.count ? keys[i + 1] : nil
            if key == "n" {
                if next == "'" || next == "’" {
                    result += "ん"; i += 2; continue
                }
                if next == "n" {
                    // In "konnichiha" the second n starts "ni". In "honn" both mean one ん.
                    let reuse = i + 2 < keys.count && "aiueoy".contains(keys[i + 2])
                    result += "ん"; i += reuse ? 1 : 2; continue
                }
                if next.map({ !"aiueoy".contains($0) }) ?? final {
                    result += "ん"; i += 1; continue
                }
            }
            if (key == next && "bcdfghjklmpqrstvwxyz".contains(key)) ||
                (key == "t" && next == "c" && i + 2 < keys.count && keys[i + 2] == "h") {
                result += "っ"; i += 1; continue
            }
            var length = min(4, keys.count - i)
            while length > 0 {
                if let syllable = kana[String(keys[i..<(i + length)])] {
                    result += syllable
                    break
                }
                length -= 1
            }
            if length == 0 { result.append(key) }
            i += max(length, 1)
        }
        return result
    }
}
