import Foundation

@main enum PortableCoreTests {
    static func main() throws {
        var assertions = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            precondition(condition(), name); assertions += 1
        }
        for layout in [PhoneKeypad.latinRows, PhoneKeypad.numberRows] {
            expect(layout.count == 4 && layout.allSatisfy { $0.count == 3 }, "four rows of three input keys")
            expect(layout.joined().allSatisfy { (1...5).contains($0.count) }, "every symbol fits a tap or flick")
        }
        let letters = PhoneKeypad.latinRows.flatMap { $0 }.joined().filter { $0.isLetter }
        expect(letters == "abcdefghijklmnopqrstuvwxyz", "grouped keys cover the alphabet in phone order")
        let digits = PhoneKeypad.numberRows.flatMap { $0 }.compactMap(\.first).filter(\.isNumber)
        expect(String(digits) == "1234567890", "digits stay in telephone order")
        do {
            typealias Context = PhoneNumberEdit.Context
            let focus = UUID()
            func window(_ before: String, _ after: String = "", document: String = "demo", id: UUID? = nil) -> Context {
                Context(document: document, focus: id ?? focus, before: before, after: after, selection: nil)!
            }
            for (raw, grouped) in [
                ("1234", "1,234"), ("12345", "12,345"), ("123456", "123,456"), ("1234567", "1,234,567"),
                ("123456789012345678", "123,456,789,012,345,678"), ("合計12345", "合計12,345"), ("−12345", "−12,345")
            ] {
                let original = window(raw, "円です。")
                let typed = raw.first?.isNumber == true ? raw : ""
                guard let edit = PhoneNumberEdit.grouping(in: original, typedDigits: typed),
                      let undo = PhoneNumberEdit.undo(in: original, removing: edit.remove, inserting: edit.insert)
                else { preconditionFailure("expected a reversible grouping for \(raw)") }
                expect(original.before.hasSuffix(edit.remove) && edit.remove.allSatisfy(\.isNumber),
                       "group only the intended digits")
                expect(String(raw.dropLast(edit.remove.count)) + edit.insert == grouped, "group \(raw)")
                expect(undo.context == window(grouped, "円です。"), "preserve the text after the caret")
                expect(String(grouped.dropLast(undo.remove.count)) + undo.insert == raw, "undo grouping \(grouped)")
            }
            for value in ["001234", "123", "1,2345", "1.2345", "1234567890123456789", "abc12345",
                          "12_3456", "全角１２３４５", "合計12,345"] {
                expect(PhoneNumberEdit.grouping(in: window(value), typedDigits: value) == nil, "leave \(value) unchanged")
            }
            for suffix in ["6", ".00", ",456", "５", "a"] {
                expect(PhoneNumberEdit.grouping(in: window("12345", suffix), typedDigits: "12345") == nil,
                       "do not group inside a number or identifier")
            }
            expect(PhoneNumberEdit.grouping(in: window("12345"), typedDigits: "2345") == nil,
                   "a visible suffix alone cannot prove the start of the number")
            expect(Context(document: "demo", focus: focus, before: "12345", after: nil, selection: "選択中") == nil,
                   "never edit across a selection")
            expect(Context(document: "", focus: focus, before: "12345", after: nil, selection: nil) == nil,
                   "require a known document")
            let long = String(repeating: "あ", count: 97)
            expect(Context(document: "demo", focus: focus, before: long, after: nil, selection: nil) == nil &&
                   Context(document: "demo", focus: focus, before: nil, after: long, selection: nil) == nil,
                   "reject oversized contexts on either side of the caret")
            let reading = window("来週のせんたく", "について")
            let correction = PhoneNumberEdit.undo(in: reading, removing: "せんたく", inserting: "選択")!
            expect(correction.context == window("来週の選択", "について") &&
                   correction.remove == "選択" && correction.insert == "せんたく", "undo only the latest conversion")
            for other in [window("来週の選択", "について", document: "other"), window("来週の選択", "について", id: UUID()),
                          window("今週の選択", "について"), window("来週の選択", "を"), window("来週の選", "択について")] {
                expect(correction.context != other, "reject changed document, focus, surroundings or cursor")
            }
            expect(PhoneNumberEdit.undo(in: reading, removing: "別の語", inserting: "選択") == nil,
                   "never record an edit to an unrelated word")
            for (text, removed) in [("1", "1"), ("1234567890", "1234567890"), ("あいうえお1234567890", "1234567890"),
                                    ("先頭123456789👨‍👩‍👧‍👦", "123456789👨‍👩‍👧‍👦"), ("前の行\n123", "123")] {
                let count = BunsetsuDeletion.characterCount(beforeCursor: text)
                expect(String(text.suffix(count)) == removed, "flick delete at most ten characters on the current line")
                let undo = PhoneNumberEdit.undo(in: window(text, "後"), removing: removed, inserting: "")!
                expect(undo.remove.isEmpty && undo.context.before + undo.insert == text && undo.context.after == "後",
                       "undo deletion without overwriting adjacent text")
            }
        }
        let systemWords = PhoneLexiconCandidates([
            (" わかば ", " 若葉 "), ("わかば", "若葉"), ("わかば", "わか葉"), ("わかば", "若羽"),
            ("", "単独の名前"), ("なまえ", "なまえ"), ("あ", " "), ("  ", "無効")
        ])
        expect(systemWords.candidates(for: "わかば", after: ["若羽", "和香葉"]) == ["若羽", "和香葉", "若葉", "わか葉"],
               "app candidates precede distinct keyboard-only lexicon pairs")
        expect(systemWords.candidates(for: "わか", after: []).isEmpty, "no partial lexicon replacement")
        expect(["", "なまえ", "あ"].allSatisfy { systemWords.candidates(for: $0, after: []).isEmpty },
               "ignore single names and blank lexicon entries")
        expect(PhoneLexiconCandidates().candidates(for: "わかば", after: ["若羽"]) == ["若羽"],
               "a fresh lexicon drops removed system suggestions")
        for direction in [-1, 1] {
            var placement = PhoneKeyPlacement()
            placement.shift(direction, in: .kana)
            expect(placement.position(for: .kana) == direction, "single flick shifts kana")
            placement.shift(direction, in: .kana)
            expect(placement.position(for: .abc) == 0, "QWERTY opens at full width")
            placement.shift(-direction, in: .abc)
            expect(placement.position(for: .kana) == 2 * direction, "preserve numeric side and kana across layouts")
            placement = PhoneKeyPlacement(savedKana: placement.kana)
            expect(placement.position(for: .kana) == 2 * direction, "restore on keyboard reopen")
            placement.shift(0, in: .kana)
            expect(placement.kana == 0, "tap cancels dual layout")
        }
        let oldSettings = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(LocalSettings()))
        expect(!oldSettings.phoneAutomaticParagraphs, "manual line breaks by default for older settings")
        expect(oldSettings.phoneKeyboardLayout == nil, "settings without a phone layout still decode")
        expect(oldSettings.phoneFlickBarModes == [.kana, .abc, .symbols, .ai, .pasteHistory, .templates, .numbers],
               "kana flicks up to QWERTY and down to the numeric pad")
        expect(PhoneFlickBarMode.allCases.count == 11, "all keyboard pages are selectable")
        expect(oldSettings.phoneABCDestination.mode(from: .kana) == .latinPad &&
               oldSettings.phoneABCDestination.mode(from: .numbers) == .latinPad &&
               oldSettings.phoneABCDestination.mode(from: .romaji) == .abc &&
               oldSettings.phoneABCDestination.mode(from: .fifty) == .abc, "ABC automatically follows the source layout")
        expect(!oldSettings.phoneFlickOnly && oldSettings.phoneWideSpace && oldSettings.phoneShowLegends &&
               oldSettings.phoneNumberRow && oldSettings.phoneRememberPlacement && oldSettings.phoneKeyPopups &&
               oldSettings.phoneSecondKey == .reverse && oldSettings.phoneTemplates.count == 6, "defaults when keys are absent")
        expect(oldSettings.speechChoiceMode == .speechCpp && !oldSettings.aiConversion, "use bundled recognition without optional refinement")
        expect(oldSettings.phonePredictions && oldSettings.phoneEnglishPredictions &&
               !oldSettings.phoneLearning && !oldSettings.phoneCopyHistory && oldSettings.phonePasteHistory,
               "prediction, learning and clipboard defaults")
        var upgraded = oldSettings
        upgraded.refineWithAppleIntelligence = true
        expect(upgraded.aiConversion, "read the legacy refinement toggle")
        upgraded.aiConversion = false
        upgraded.speechChoiceMode = .apple
        upgraded.phoneAutomaticParagraphs = true
        upgraded.phoneFlickSensitivity = .high
        upgraded.phoneCopyHistory = true
        upgraded.phoneLearning = true
        upgraded.phoneLearningReset = 2
        let reopened = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(upgraded))
        expect(!reopened.aiConversion && reopened.speechChoiceMode == .apple &&
               reopened.phoneFlickSensitivity == .high && reopened.phoneCopyHistory && reopened.phoneLearning &&
               reopened.phoneLearningReset == 2 && reopened.phoneAutomaticParagraphs, "engine and keyboard options survive restart")
        for (raw, expected) in [("本当に句点。が多いね。", "本当に句点が多いね。"),
                                ("一つ一つしっかりと。実装します。", "一つ一つしっかりと実装します。"),
                                ("特に最初の。音を。落とさなくなりました。", "特に最初の音を落とさなくなりました。"),
                                ("iPhone。の音声入力を。改善します。", "iPhoneの音声入力を改善します。"),
                                ("届きました。次の資料も確認します。", "届きました。次の資料も確認します。")] {
            let processed = TextPipeline.process(PhoneSentenceJoin.repair(raw), entries: [], removeFillers: true)
            expect(processed == expected && LocalPunctuationModel.refine(processed) == expected,
                   "speech.cpp preserves sentence boundaries with optional refinement on or off: \(raw)")
        }
        expect(oldSettings.phoneContextKanji, "context ranking defaults on for older settings")
        var noAI = oldSettings
        noAI.phoneContextKanji = false
        let decodedNoAI = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(noAI))
        expect(!decodedNoAI.phoneContextKanji && !decodedNoAI.aiConversion, "keyboard preference survives independently")
        let contextWords = ["選択", "洗濯"]
        let sample = KanaContext(reading: "せんたく", before: "別の行\n汚れたシャツを", after: "する\n次の行", words: contextWords)
        expect(sample?.prompt == "\u{EE02}汚れたシャツを\u{EE07}する\u{EE00}センタク\u{EE01}", "only current line enters context")
        expect(KanaContext(reading: "せんたく", before: "", after: "", words: contextWords) == nil &&
               KanaContext(reading: "せんたく", before: "項目を", after: "", words: ["選択"]) == nil &&
               KanaContext(reading: "ABC", before: "項目を", after: "", words: contextWords) == nil,
               "skip context-free, unambiguous and non-kana requests")
        let order = oldSettings.phoneFlickBarModes
        expect(PhoneFlickBarMode.kana.adjacent(in: order, forward: false) == .numbers &&
               PhoneFlickBarMode.numbers.adjacent(in: order, forward: true) == .kana, "both directions wrap")
        expect(PhoneFlickBarMode.latinPad.adjacent(in: order, forward: true) == .kana, "return to order from ABC shortcut")
        expect(PhoneFlickBarMode.abc.adjacent(in: [], forward: false) == .kana &&
               PhoneFlickBarMode.abc.adjacent(in: [.abc], forward: true) == .abc, "empty and single-page rotations")
        expect(PhoneFlickBarMode.kana.adjacent(in: [.kana, .symbols, .abc], forward: true) == .symbols, "custom order")
        var customized = oldSettings
        customized.phoneFlickBarOrder = ["kana", "numbers", "emoji", "abc"]
        expect(customized.phoneFlickBarModes == [.kana, .numbers, .emoji, .abc], "a saved bar order overrides defaults")
        customized.phoneJapaneseMode = .romaji
        expect(customized.phoneFlickBarModes == [.romaji, .numbers, .emoji, .abc], "replace the primary Japanese layout")
        customized.phoneFlickBarModes = [.abc, .romaji, .kana, .numbers]
        customized.phoneJapaneseMode = .kana
        expect(customized.phoneFlickBarModes == [.abc, .kana, .romaji, .numbers], "swap existing Japanese layouts")
        customized.phoneABCDestination = .abc
        customized.phoneSecondKey = .left
        customized.phoneTemplates = []
        customized.phoneFlickOnly = true
        customized.phoneWideSpace = false
        customized.phoneShowLegends = false
        customized.phoneNumberRow = false
        customized.phoneRememberPlacement = false
        customized.phoneKeyPopups = false
        let saved = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(customized))
        expect(saved == customized && saved.phoneTemplates.isEmpty && saved.phoneABCDestination.mode(from: .kana) == .abc &&
               saved.phoneSecondKey == .left && saved.phoneFlickOnly && !saved.phoneWideSpace && !saved.phoneShowLegends &&
               !saved.phoneNumberRow && !saved.phoneRememberPlacement && !saved.phoneKeyPopups, "persist keyboard options and intentionally empty templates")
        expect(oldSettings.phoneHaptics == .strong, "older settings use strong haptics")
        var feedbackSettings = oldSettings
        for level in PhoneHaptics.allCases {
            feedbackSettings.phoneHaptics = level
            let restored = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(feedbackSettings))
            expect(restored.phoneHaptics == level, "haptics level persists")
        }
        feedbackSettings.phoneHapticsLevel = "future-intensity"
        let fallback = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(feedbackSettings))
        expect(fallback.phoneHaptics == .strong, "unknown haptics level preserves the shared session")
        var barSettings = oldSettings
        let optionalModes = PhoneFlickBarMode.allCases.filter { !oldSettings.phoneFlickBarModes.contains($0) }
        expect(optionalModes == [.fifty, .romaji, .latinPad, .emoji], "extra layouts are opt-in")
        barSettings.phoneFlickBarModes = [.fifty, .kana, .symbols, .latinPad]
        let customOrder = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(barSettings))
        expect(customOrder.phoneFlickBarModes == [.fifty, .kana, .symbols, .latinPad], "extra layouts keep their order")
        barSettings.phoneFlickBarModes = PhoneFlickBarMode.defaultOrder
        expect(barSettings.phoneFlickBarModes == oldSettings.phoneFlickBarModes, "reset removes optional layouts")
        barSettings.phoneFlickBarModes = [.emoji, .kana, .abc, .emoji]
        expect(barSettings.phoneFlickBarModes == [.emoji, .kana, .abc], "respect order and drop duplicates")
        barSettings.phoneFlickBarModes = []
        expect(barSettings.phoneFlickBarModes == [.kana], "empty order falls back to kana")
        barSettings.phoneFlickBarOrder = ["future-mode", "abc", "numbers", "abc"]
        let future = try JSONDecoder().decode(LocalSettings.self, from: JSONEncoder().encode(barSettings))
        expect(future.phoneFlickBarModes == [.abc, .numbers], "unknown mode preserves known settings")
        expect(VoiceSeedLink(url: VoiceSeedLink.keyboardSettingsURL) == .keyboardSettings, "settings handoff needs no shared activation ticket")
        expect(VoiceSeedLink(url: URL(string: "koenotane://keyboard-settings?url=elsewhere")!) == nil, "settings handoff is a fixed destination")
        var spoken = TranscriptBuffer(paragraphPause: 1.2)
        let tap = 1.5
        spoken.update(start: 0, end: 1, text: "きょうは", isFinal: false)
        expect(spoken.paragraphs(at: [tap]) == ["きょうは", ""], "newline before more speech arrives")
        spoken.update(start: 0, end: 3, text: "今日は晴れ。明日も晴れ。", isFinal: true,
                      words: [.init(midpoint: 0.4, offset: 0), .init(midpoint: 2.3, offset: 6)])
        expect(spoken.paragraphs(at: [tap], finalOnly: true) == ["今日は晴れ。", "明日も晴れ。"],
               "final spelling revisions retain the break at the spoken word")
        expect(spoken.paragraphs(at: [0, tap, tap, 4], finalOnly: true) == ["", "今日は晴れ。", "", "明日も晴れ。", ""],
               "leading, repeated and trailing line breaks survive")
        expect(spoken.paragraphs(at: []) == [spoken.preview], "no tap preserves ordinary punctuation and paragraphs")
        let now = Date()
        var state = SessionSnapshot(); state.activate(at: now); state.phase = .ready
        expect(state.isLive(at: now), "fresh heartbeat")
        expect(!state.isLive(at: now.addingTimeInterval(3)), "dead process cannot stay ready")
        let request = CaptureRequest(id: UUID(), sessionID: state.sessionID!, focusID: UUID(), documentID: "synthetic", startedAt: now)
        expect(state.begin(request, at: now), "start current request")
        let metrics = DictationMetrics(speechSeconds: 1, finalizationMilliseconds: 10, refinementMilliseconds: 0, refinementApplied: false)
        expect(state.publish(.init(request: request, text: "合成の文章", metrics: metrics, createdAt: now)), "publish once")
        expect(state.claimDelivery(requestID: request.id, focusID: UUID(), documentID: request.documentID, now: now) == nil, "new focus cannot claim")
        expect(state.claimDelivery(requestID: request.id, focusID: request.focusID, documentID: "other", now: now) == nil, "new document cannot claim")
        expect(state.claimDelivery(requestID: request.id, focusID: request.focusID, documentID: request.documentID, now: now) != nil, "claim same focus")
        expect(state.claimDelivery(requestID: request.id, focusID: request.focusID, documentID: request.documentID, now: now) == nil, "never insert duplicate")
        state.disconnect(); expect(!state.isLive(at: now), "disconnect")
        expect(state.history.count == 1, "manual recovery remains")
        for _ in 0..<8 {
            state.activate(at: now); state.phase = .ready
            let next = CaptureRequest(id: UUID(), sessionID: state.sessionID!, focusID: UUID(), documentID: "synthetic", startedAt: now)
            expect(state.begin(next, at: now), "history start")
            expect(state.publish(.init(request: next, text: "合成", metrics: metrics, createdAt: now)), "history publish")
        }
        expect(state.history.count == 5, "bounded history")
        expect(TextPipeline.process("えー、こえの種を15時に送らないでください。", entries: [.init(heard: "こえの種", written: "こえのたね")], removeFillers: true) == "こえのたねを15時に送らないでください。", "numbers and negation")
        expect(TextPipeline.removeFillers("「えっと」と書く") == "「えっと」と書く", "quotes stay")
        expect(!TextPipeline.acceptsRefinement(original: "15時に3人", candidate: "16時に3人"), "reject changed facts")
        expect(TextAccuracy.characterErrorRate(reference: "明日は晴れ", candidate: "明日は雨れ") == 0.2, "CER is measured")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceSeedSynthetic-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let a = try SharedSessionStore(directory: url), b = try SharedSessionStore(directory: url)
        try a.update {
            $0.settings.removeFillers = false
            $0.settings.phoneFlickBarModes = [.numbers, .kana]
            $0.settings.phoneHaptics = .off
            $0.settings.tabletKeyboardPosition = .right
        }
        try b.update { $0.message = "fixture" }
        let read = try a.read()
        expect(!read.settings.removeFillers && read.message == "fixture", "no cross-process lost update")
        expect(read.settings.phoneHaptics == .off, "shared store keeps a disabled haptics preference")
        expect(read.settings.phoneFlickBarModes == [.numbers, .kana] && read.settings.tabletKeyboardPosition == .right,
               "keyboard order survives a second process update without changing iPad settings")
        try a.update { value in
            do { try b.update { $0.message = "must not write" }; preconditionFailure("lock did not protect state") }
            catch SharedStoreError.busy { assertions += 1 }
            value.message = "protected"
        }
        let command = SessionCommand(kind: .activate)
        try a.enqueue(command); try a.enqueue(command)
        let first = try a.nextCommand(at: Date()), duplicate = try a.nextCommand(at: Date())
        expect(first?.id == command.id && duplicate == nil, "replay protection")
        var onsetRequest = CaptureRequest(id: UUID(), sessionID: UUID(), focusID: UUID(),
                                          documentID: "onset", startedAt: Date())
        try a.enqueue(.init(kind: .start, request: onsetRequest))
        let previous = try b.nextCommand(at: Date())
        expect(previous?.request?.id == onsetRequest.id && previous?.request?.audioStartHostTime == nil,
               "older keyboard request without a clock still works")
        onsetRequest.audioStartHostTime = 9_007_199_254_740_993
        try b.enqueue(.init(kind: .start, request: onsetRequest))
        let timed = try a.nextCommand(at: Date())
        expect(timed?.request?.audioStartHostTime == onsetRequest.audioStartHostTime, "microphone timestamp survives the shared queue exactly")
        let path = url.appendingPathComponent("session.json"), damaged = Data("synthetic damage".utf8)
        try damaged.write(to: path)
        do { try a.update { $0.message = "must not replace" }; preconditionFailure("damaged state was overwritten") }
        catch SharedStoreError.damaged { assertions += 1 }
        let preserved = try Data(contentsOf: path)
        expect(preserved == damaged, "damaged state stays intact")
        print("PASS: \(assertions) iOS shared-core assertions; synthetic data only")
    }
}
