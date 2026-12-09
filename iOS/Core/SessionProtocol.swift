import Foundation

enum SessionPhase: String, Codable, Sendable {
    case inactive, preparing, ready, listening, processing, failed
    var label: String {
        switch self {
        case .inactive: "本体アプリでマイクを準備"
        case .preparing: "準備中"
        case .ready: "タップして話す"
        case .listening: "聞き取り中"
        case .processing: "文章を確定中"
        case .failed: "本体アプリを確認"
        }
    }
}

struct CaptureRequest: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var sessionID: UUID
    var focusID: UUID
    var documentID: String
    var startedAt: Date
    var stoppedAt: Date?
    var benchmarkID: String?
    var reviewBeforeInsertion: Bool?
    // Same boot-relative clock as AVAudioTime.hostTime. Never infer onset from the launch ticket.
    var audioStartHostTime: UInt64?
    // Only an explicit iPhone keyboard start may set an unresolved draft aside.
    var parkPreviousDraft: Bool?
}

struct SessionCommand: Codable, Equatable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case activate, start, lineBreak, stop, cancel, disconnect, showSettings }
    var id = UUID()
    var kind: Kind
    var createdAt = Date()
    var request: CaptureRequest?
    var keyboardLaunch: KeyboardLaunch?
    var preservePreview: Bool? = nil
}

/// An unfinished local draft. It is never automatically delivered to a new
/// input field; recovery requires an explicit tap in the visible keyboard.
struct RetainedDraft: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var text: String
    var date: Date
    var isInterruptedPreview: Bool?
}

struct KeyboardLaunch: Codable, Equatable, Sendable {
    var id = UUID()
    var documentID: String
    var createdAt: Date
    var keyboardID: UUID?
}

struct DictationMetrics: Codable, Equatable, Sendable {
    var speechSeconds: Double
    var finalizationMilliseconds: Double
    var refinementMilliseconds: Double
    var firstPreviewMilliseconds: Double?
    var refinementApplied: Bool
    var insertionMilliseconds: Double? = nil
}

struct TextDelivery: Codable, Equatable, Sendable, Identifiable {
    enum Status: String, Codable, Sendable { case pending, claimed, inserted, focusChanged }
    var id: UUID { request.id }
    var request: CaptureRequest
    var text: String
    var metrics: DictationMetrics
    var createdAt: Date
    var status: Status = .pending
}

struct LocalHistoryEntry: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var text: String
    var date: Date
    var metrics: DictationMetrics
}

enum ReviewTextSize: String, Codable, CaseIterable, Sendable {
    case standard = "標準", large = "大", extraLarge = "特大"
    var points: Int {
        switch self { case .standard: 20; case .large: 24; case .extraLarge: 30 }
    }
}

enum PhoneHaptics: String, CaseIterable, Sendable {
    case off, light, strong

    var title: String {
        switch self {
        case .off: "オフ"
        case .light: "弱"
        case .strong: "強"
        }
    }
}

enum PhoneFlickBarMode: String, CaseIterable, Sendable {
    case kana, fifty, romaji, abc, numbers, latinPad, symbols, templates, pasteHistory, emoji, ai

    static let defaultOrder: [Self] = [.kana, .abc, .symbols, .ai, .pasteHistory, .templates, .numbers]
    static let japaneseModes: [Self] = [.kana, .fifty, .romaji]

    var title: String {
        switch self {
        case .kana: "かな（フリック）"
        case .fifty: "50音"
        case .romaji: "ローマ字"
        case .abc: "英字"
        case .numbers: "数字（テンキー）"
        case .latinPad: "英字（テンキー）"
        case .symbols: "数字・記号"
        case .templates: "定型文"
        case .pasteHistory: "ペースト履歴"
        case .emoji: "絵文字"
        case .ai: "AI変換"
        }
    }

    func adjacent(in order: [Self], forward: Bool) -> Self {
        // A shortcut such as ABC can open a page outside the user's rotation.
        guard let index = order.firstIndex(of: self) else { return order.first ?? .kana }
        return order[(index + (forward ? 1 : order.count - 1)) % order.count]
    }

    static func normalized(_ proposed: [Self]) -> [Self] {
        var seen = Set<Self>()
        let modes = proposed.filter { seen.insert($0).inserted }
        return modes.isEmpty ? [.kana] : modes
    }
}

enum PhoneABCDestination: String, CaseIterable, Sendable {
    case automatic, latinPad, abc

    func mode(from source: PhoneFlickBarMode) -> PhoneFlickBarMode {
        switch self {
        case .automatic: source == .kana || source == .numbers ? .latinPad : .abc
        case .latinPad: .latinPad
        case .abc: .abc
        }
    }
}

enum PhoneSecondKey: String, Sendable { case reverse, left }

enum PhoneSpeechEngine: String, CaseIterable, Sendable {
    case speechCpp = "speech.cpp"
    case apple = "Apple標準"
}

enum PhoneFlickSensitivity: String, CaseIterable, Sendable {
    case low = "低め", standard = "標準", high = "高め"
    var distance: Double {
        switch self { case .low: 20; case .standard: 14; case .high: 9 }
    }
}

struct LocalSettings: Codable, Equatable, Sendable {
    private var speechChoice: String?
    var speechChoiceMode: PhoneSpeechEngine {
        get { speechChoice.flatMap(PhoneSpeechEngine.init(rawValue:)) ?? .speechCpp }
        set { speechChoice = newValue.rawValue }
    }
    // Read the previous on/off setting until the user makes a new choice.
    private var useConversion: Bool?
    var aiConversion: Bool {
        get { useConversion ?? refineWithAppleIntelligence }
        set { useConversion = newValue }
    }
    private var automaticParagraphs: Bool?
    var phoneAutomaticParagraphs: Bool {
        get { automaticParagraphs ?? false }
        set { automaticParagraphs = newValue }
    }
    private var contextKanji: Bool?
    var phoneContextKanji: Bool {
        get { contextKanji ?? true }
        set { contextKanji = newValue }
    }
    private var predictKana: Bool?
    private var predictEnglish: Bool?
    private var learnChoices: Bool?
    private var resetChoices: Int?
    private var sensitivity: String?
    private var savePastes: Bool?
    private var saveCopies: Bool?
    private var resetPastes: Int?
    var phonePredictions: Bool {
        get { predictKana ?? true }
        set { predictKana = newValue }
    }
    var phoneEnglishPredictions: Bool {
        get { predictEnglish ?? true }
        set { predictEnglish = newValue }
    }
    var phoneLearning: Bool {
        get { learnChoices ?? false }
        set { learnChoices = newValue }
    }
    var phoneLearningReset: Int {
        get { resetChoices ?? 0 }
        set { resetChoices = newValue }
    }
    var phoneFlickSensitivity: PhoneFlickSensitivity {
        get { sensitivity.flatMap(PhoneFlickSensitivity.init(rawValue:)) ?? .standard }
        set { sensitivity = newValue.rawValue }
    }
    var phonePasteHistory: Bool {
        get { savePastes ?? true }
        set { savePastes = newValue }
    }
    var phoneCopyHistory: Bool {
        get { saveCopies ?? false }
        set { saveCopies = newValue }
    }
    var phoneHistoryReset: Int {
        get { resetPastes ?? 0 }
        set { resetPastes = newValue }
    }
    var removeFillers = true
    var refineWithAppleIntelligence = false
    var saveHistory = true
    var sessionMinutes = 5
    var dictionary: [DictionaryEntry] = []
    // Optional so settings saved by iPhone-only builds remain readable.
    var reviewTextSize: ReviewTextSize?
    // Read only when presenting manual conversion candidates.
    var preferredCandidates: [DictionaryEntry]?

    mutating func prefer(_ entry: DictionaryEntry) {
        guard !entry.heard.isEmpty, !entry.written.isEmpty, entry.heard.count <= 120, entry.written.count <= 120 else { return }
        var entries = preferredCandidates ?? []
        entries.removeAll { $0.id == entry.id || ($0.heard == entry.heard && $0.written == entry.written) }
        guard entries.count < 2000 else { return }
        entries.insert(entry, at: 0)
        preferredCandidates = entries
    }
    var phoneKeyboardLayout: PhoneKeyboardLayout?
    var phoneHapticsLevel: String?
    var phoneHaptics: PhoneHaptics {
        get { phoneHapticsLevel.flatMap(PhoneHaptics.init(rawValue:)) ?? .strong }
        set { phoneHapticsLevel = newValue.rawValue }
    }
    // Older snapshots omit this key. Unknown future modes must not break the entire shared session.
    var phoneFlickBarOrder: [String]?
    var phoneFlickBarModes: [PhoneFlickBarMode] {
        get {
            guard let phoneFlickBarOrder else { return PhoneFlickBarMode.defaultOrder }
            return PhoneFlickBarMode.normalized(phoneFlickBarOrder.compactMap(PhoneFlickBarMode.init(rawValue:)))
        }
        set { phoneFlickBarOrder = PhoneFlickBarMode.normalized(newValue).map(\.rawValue) }
    }
    // Keep the first Japanese layout in the bar aligned with the Japanese return key.
    var phoneJapaneseMode: PhoneFlickBarMode {
        get { phoneFlickBarModes.first(where: PhoneFlickBarMode.japaneseModes.contains) ?? .kana }
        set {
            guard PhoneFlickBarMode.japaneseModes.contains(newValue) else { return }
            var modes = phoneFlickBarModes
            if let index = modes.firstIndex(where: PhoneFlickBarMode.japaneseModes.contains) {
                if let existing = modes.firstIndex(of: newValue) { modes.swapAt(index, existing) }
                else { modes[index] = newValue }
            } else { modes.insert(newValue, at: 0) }
            phoneFlickBarModes = modes
        }
    }

    // All storage is optional so old snapshots and unknown future picker values remain readable.
    private var flickOnly: Bool?
    private var wideSpace: Bool?
    private var showLegends: Bool?
    private var numberRow: Bool?
    private var rememberPlacement: Bool?
    private var keyPopups: Bool?
    private var secondKey: String?
    private var abcDestination: String?
    private var templates: [String]?

    var phoneFlickOnly: Bool {
        get { flickOnly ?? false }
        set { flickOnly = newValue }
    }
    var phoneWideSpace: Bool {
        get { wideSpace ?? true }
        set { wideSpace = newValue }
    }
    var phoneShowLegends: Bool {
        get { showLegends ?? true }
        set { showLegends = newValue }
    }
    var phoneNumberRow: Bool {
        get { numberRow ?? true }
        set { numberRow = newValue }
    }
    var phoneRememberPlacement: Bool {
        get { rememberPlacement ?? true }
        set { rememberPlacement = newValue }
    }
    var phoneKeyPopups: Bool {
        get { keyPopups ?? true }
        set { keyPopups = newValue }
    }
    var phoneSecondKey: PhoneSecondKey {
        get { secondKey.flatMap(PhoneSecondKey.init(rawValue:)) ?? .reverse }
        set { secondKey = newValue.rawValue }
    }
    var phoneABCDestination: PhoneABCDestination {
        get { abcDestination.flatMap(PhoneABCDestination.init(rawValue:)) ?? .automatic }
        set { abcDestination = newValue.rawValue }
    }
    static let defaultTemplates = [
        "お疲れさまです。", "よろしくお願いします。", "ありがとうございます！",
        "了解です！", "今向かっています。", "少し遅れます。すみません🙏"
    ]
    var phoneTemplates: [String] {
        get { templates ?? Self.defaultTemplates }
        set { templates = newValue }
    }
    var tabletKeyboardSize: TabletKeyboardSize?
    var tabletKeyboardPosition: TabletKeyboardPosition?
}

struct SessionSnapshot: Codable, Equatable, Sendable {
    var schemaVersion = 1
    var sessionID: UUID?
    var phase: SessionPhase = .inactive
    var heartbeat: Date?
    var expiresAt: Date?
    var request: CaptureRequest?
    var preview = ""
    var retainedDraft: RetainedDraft?
    // Separate from the active delivery slot and from optional dictation history.
    // Older sessions omit this key. Never promote an old draft on completion.
    var parkedDrafts: [RetainedDraft]?
    // Optional for compatibility with snapshots written by earlier builds.
    var finishedRequestID: UUID?
    var keyboardLaunch: KeyboardLaunch?
    var level: Double = 0
    var keyboardActivationTicket: KeyboardLaunch?
    var hostIsForeground: Bool?
    // State labels only; never input text, identifiers, or audio.
    var keyboardHandoffTrace: String?
    var message = ""
    var commands: [SessionCommand] = []
    var handledCommandIDs: [UUID] = []
    var delivery: TextDelivery?
    var history: [LocalHistoryEntry] = []
    var settings = LocalSettings()
    var benchmarks: [BenchmarkResult] = []

    func isLive(at now: Date) -> Bool {
        guard let heartbeat, let expiresAt, sessionID != nil,
              phase != .inactive, phase != .failed, now < expiresAt else { return false }
        let age = now.timeIntervalSince(heartbeat)
        return age >= -1 && age <= 2
    }

    // Stopping audio needs only the matching capture. Inserting its result
    // additionally requires the original, still connected keyboard and field.
    var keyboardRecording: CaptureRequest? {
        guard phase == .listening, let request, request.sessionID == sessionID,
              request.reviewBeforeInsertion == true, request.documentID != "local-app",
              request.stoppedAt == nil else { return nil }
        return request
    }

    func ownsCapture(_ pending: CaptureRequest?, document: String, focus: UUID) -> Bool {
        guard let pending, let request, pending.id == request.id, pending.sessionID == sessionID,
              pending.sessionID == request.sessionID, pending.focusID == focus, request.focusID == focus,
              !document.isEmpty, pending.documentID == document, request.documentID == document else { return false }
        return true
    }

    mutating func stopFromKeyboard(_ expected: CaptureRequest, at now: Date) throws -> Bool {
        guard var current = keyboardRecording, current.id == expected.id,
              current.sessionID == expected.sessionID, current.focusID == expected.focusID,
              current.documentID == expected.documentID else { return false }
        if commands.contains(where: { $0.request?.id == current.id && ($0.kind == .stop || $0.kind == .cancel) }) {
            return false
        }
        guard commands.count < 16 else { throw SharedStoreError.busy }
        current.stoppedAt = now
        commands.append(.init(kind: .stop, createdAt: now, request: current))
        return true
    }

    func keyboardGuidance(at now: Date) -> String {
        if isLive(at: now) {
            switch phase {
            case .preparing: return "マイクに接続しています…"
            case .listening: return "音声を認識中…"
            case .processing: return "文章を確定中…"
            default: return ""
            }
        }
        return "マイクを押すと、オトナの音声入力 こえのたねが一度開きます。戻ると聞き取りが始まります。"
    }

    mutating func claimKeyboardLaunch(documentID: String, keyboardID: UUID? = nil, at now: Date) -> Bool {
        guard let launch = keyboardLaunch else { return false }
        let age = now.timeIntervalSince(launch.createdAt)
        guard age >= -1 && age <= 60 else { keyboardLaunch = nil; return false }
        guard phase == .ready, isLive(at: now), hostIsForeground != true else { return false }
        // A document proxy may be recreated when the host application resumes.
        // Only the keyboard process that issued the launch can rebind it.
        if let owner = launch.keyboardID {
            guard owner == keyboardID else { return false }
        } else {
            guard launch.documentID == documentID else { return false }
        }
        keyboardLaunch = nil
        return true
    }

    mutating func consumeActivationTicket(_ id: UUID, at now: Date) -> KeyboardLaunch? {
        guard let ticket = keyboardActivationTicket, ticket.id == id else { return nil }
        keyboardActivationTicket = nil
        let age = now.timeIntervalSince(ticket.createdAt)
        return age >= -1 && age <= 60 ? ticket : nil
    }

    mutating func renewStandby(at now: Date) {
        expiresAt = now.addingTimeInterval(Double(min(10, max(1, settings.sessionMinutes))) * 60)
    }

    mutating func refreshHeartbeat(at now: Date) {
        heartbeat = now
        if phase == .listening || phase == .processing { renewStandby(at: now) }
    }

    mutating func activate(at now: Date) {
        retainUnfinishedPreview(at: now)
        sessionID = UUID()
        phase = .preparing
        heartbeat = now
        renewStandby(at: now)
        request = nil; delivery = nil; preview = ""; level = 0; message = ""
    }

    mutating func disconnect(message: String = "") {
        retainUnfinishedPreview()
        phase = .inactive; sessionID = nil; heartbeat = nil; expiresAt = nil
        request = nil; keyboardLaunch = nil; preview = ""; level = 0; self.message = message
        // Keep completed text available for manual recovery, never auto-insert it again.
        if delivery?.status == .pending { delivery?.status = .focusChanged }
    }

    mutating func begin(_ next: CaptureRequest, at now: Date) -> Bool {
        guard request == nil, phase == .ready, isLive(at: now), next.sessionID == sessionID,
              now.timeIntervalSince(next.startedAt) >= -1,
              now.timeIntervalSince(next.startedAt) <= 5 else { return false }
        if next.parkPreviousDraft == true {
            guard next.reviewBeforeInsertion == true, next.stoppedAt == nil,
                  !next.documentID.isEmpty, next.documentID != "local-app",
                  next.id != retainedDraft?.id, next.id != finishedRequestID,
                  parkedDrafts?.contains(where: { $0.id == next.id }) != true else { return false }
            // Validate first, then move the draft and start recording under one store lock.
            if let draft = retainedDraft {
                parkedDrafts = [draft] + (parkedDrafts ?? [])
                retainedDraft = nil
            }
        } else if retainedDraft != nil {
            return false
        }
        request = next; delivery = nil; phase = .listening; preview = ""; level = 0; message = ""
        renewStandby(at: now)
        return true
    }

    mutating func finishWithoutDelivery(_ id: UUID, preservingPreview: Bool = false) {
        // A rejected/stale command must never clear a different active request.
        if request?.id == id {
            if preservingPreview { retainUnfinishedPreview() }
            request = nil; preview = ""; level = 0
        }
        finishedRequestID = id
    }

    mutating func retainUnfinishedPreview(at now: Date = Date()) {
        guard let request, !preview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        retainedDraft = .init(id: request.id, text: preview, date: now, isInterruptedPreview: true)
        keyboardLaunch = nil
    }

    // Only for the user's explicit recovery or discard action, never automatic paste.
    mutating func takeParkedDraft(_ id: UUID) -> RetainedDraft? {
        guard request == nil, let index = parkedDrafts?.firstIndex(where: { $0.id == id }) else { return nil }
        let draft = parkedDrafts?.remove(at: index)
        if parkedDrafts?.isEmpty == true { parkedDrafts = nil }
        return draft
    }

    mutating func takeRetainedDraft(_ id: UUID) -> RetainedDraft? {
        guard request == nil, let draft = retainedDraft, draft.id == id else { return nil }
        retainedDraft = nil; keyboardLaunch = nil
        return draft
    }

    mutating func reviseDraft(_ id: UUID, replacing expected: String, with text: String) -> Bool {
        guard request == nil, retainedDraft?.id == id, retainedDraft?.text == expected else { return false }
        retainedDraft?.text = text
        return true
    }

    mutating func publish(_ next: TextDelivery) -> Bool {
        guard request?.id == next.id, request?.focusID == next.request.focusID,
              next.request.sessionID == sessionID, !next.text.isEmpty else { return false }
        if request?.reviewBeforeInsertion == true {
            retainedDraft = .init(id: next.id, text: next.text, date: next.createdAt)
            delivery = nil
        } else {
            delivery = next
        }
        preview = ""; request = nil; level = 0; finishedRequestID = next.id
        if settings.saveHistory {
            history.removeAll { $0.id == next.id }
            history.insert(.init(id: next.id, text: next.text, date: next.createdAt, metrics: next.metrics), at: 0)
            history = Array(history.prefix(5))
        }
        return true
    }

    // Claim before touching UIKit: a crash may require copying from history, but cannot duplicate text.
    mutating func claimDelivery(requestID: UUID, focusID: UUID, documentID: String,
                                now: Date) -> TextDelivery? {
        guard var value = delivery, value.status == .pending,
              value.id == requestID, value.request.focusID == focusID,
              value.request.documentID == documentID,
              value.request.sessionID == sessionID,
              now.timeIntervalSince(value.createdAt) >= -1,
              now.timeIntervalSince(value.createdAt) <= 30 else { return nil }
        value.status = .claimed; delivery = value
        return value
    }
}

/// Switching alphabets does not change where the user put the kana pad.
struct PhoneKeyPlacement {
    private(set) var kana: Int
    private var other: Int = 0

    init(savedKana: Int = 0) { kana = (-2...2).contains(savedKana) ? savedKana : 0 }
    func position(for mode: PhoneFlickBarMode) -> Int { mode == .kana ? kana : other }
    mutating func shift(_ direction: Int, in mode: PhoneFlickBarMode) {
        if mode == .kana {
            kana = direction == 0 ? 0 : (direction * kana > 0 ? 2 : 1) * direction
        } else { other = direction }
    }
}
