import AVFAudio
import Foundation
import SwiftUI
import UIKit

@MainActor final class DictationModel: ObservableObject {
    @Published private(set) var state = SessionSnapshot()
    @Published private(set) var modelReady = PhoneParakeet.bundled
    private var speechEngine = PhoneParakeet()
    @Published private(set) var changingEngine = false
    var canChangeEngine: Bool {
        !changingEngine && !activating && [.ready, .failed, .inactive].contains(state.phase) && state.request == nil
    }
    var missingModelText: String {
        state.settings.speechChoiceMode == .apple ? "Appleの日本語モデルを準備してください。" : PhoneParakeet.missing
    }

    func selectEngine(_ choice: PhoneSpeechEngine) async {
        guard canChangeEngine, choice != state.settings.speechChoiceMode || !modelReady else { return }
        changingEngine = true
        defer { changingEngine = false }
        do {
            if !synthetic {
                if choice == .apple { try await JapaneseSpeechModel.install() }
                else if !PhoneParakeet.bundled { throw DictationFailure.message(PhoneParakeet.missing) }
            }
            // A keyboard request may have arrived while an asset was preparing.
            let warm = state.phase == .ready
            try update { value in
                guard value.request == nil, [.ready, .inactive, .failed].contains(value.phase) else {
                    throw DictationFailure.message("音声入力が終わってから、もう一度選んでください。")
                }
                value.settings.speechChoiceMode = choice
                if warm { value.phase = .preparing }
            }
            modelReady = true
            if warm {
                prepared?.cancel()
                prepared = nil
                speechEngine = PhoneParakeet()
                await rewarm()
            }
        } catch { errorMessage = error.localizedDescription }
    }
    var microphonePreparationTitle: String {
        AVAudioApplication.shared.recordPermission == .granted ? "マイクを準備" : "続ける"
    }
    @Published var errorMessage = ""
    @Published var selectedTab = 0
    @Published var showSetup = false
    @Published var showKeyboardReturn = false
    @Published private(set) var needsKeyboardMicrophoneSettings = false
    private var store: SharedSessionStore?
    private let microphone = MicrophoneSession()
    private var prepared: OnDeviceCapture?
    private var active: OnDeviceCapture?
    private var processingCapture: OnDeviceCapture?
    private var poller: Task<Void, Never>?
    private var finishing: Task<Void, Never>?
    private var generation = UUID()
    private var heartbeatAt = Date.distantPast
    private var pendingDisconnect: (sessionID: UUID?, message: String)?
    private var pendingPeak: (requestID: UUID, level: Double)?
    private var pendingPreview: (requestID: UUID, text: String)?
    private var activating = false
    private let synthetic: Bool
    private let syntheticUI: Bool
    private var syntheticPhrase: String {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--correction-fixture") { return "斎藤の洗濯をまた確認します。" }
        #endif
        return "明日の打ち合わせは午後3時からです。"
    }
    private var syntheticParagraphs: [String] = []
    private var lastDeliveryTrace = ""
    private var initialized = false
    private var isForeground = true
    private var pendingKeyboardTicket: UUID?
    private var lastHandoffTrace = ""

    init() {
        #if DEBUG
        syntheticUI = ProcessInfo.processInfo.arguments.contains("--synthetic-ui")
        synthetic = syntheticUI || ProcessInfo.processInfo.arguments.contains("--synthetic-dictation")
        #else
        synthetic = false
        syntheticUI = false
        #endif
        microphone.onInterruption = { [weak self] in self?.disconnect(message: "通話や音声経路の変更によりマイクを終了しました。") }
    }

    func initialize() async {
        guard store == nil else { return }
        do {
            if syntheticUI {
                store = try SharedSessionStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("VoiceSeed-UI-" + UUID().uuidString))
            } else { store = try AppGroupContainer.open() }
            IOSPreparationTrace.step(synthetic ? "mode.synthetic" : "mode.realMicrophone")
            try await updateWhenAvailable(generation) { $0.disconnect() }
            if let delivery = state.delivery {
                lastDeliveryTrace = delivery.id.uuidString + delivery.status.rawValue
            }
            if synthetic { modelReady = true }
            else if state.settings.speechChoiceMode == .apple {
                modelReady = await JapaneseSpeechModel.ready()
            }
            initialized = true
            #if DEBUG
            if syntheticUI && ProcessInfo.processInfo.arguments.contains("--synthetic-keyboard-return") {
                let ticket = KeyboardLaunch(documentID: "synthetic-return-field", createdAt: Date())
                try store?.update { $0.keyboardActivationTicket = ticket }
                pendingKeyboardTicket = ticket.id
            }
            #endif
            await activatePendingKeyboardTicket()
            poller = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    await self.poll()
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func handleIncomingURL(_ url: URL) {
        guard let route = VoiceSeedLink(url: url) else { return }
        switch route {
        case .settings: selectedTab = 4
        case .keyboardSettings:
            Task { await openDeviceSettings() }
        case .dictate(let ticket):
            isForeground = true
            pendingKeyboardTicket = ticket
            Task {
                await initialize()
                await activatePendingKeyboardTicket()
            }
        }
    }

    private func activatePendingKeyboardTicket() async {
        guard initialized, let id = pendingKeyboardTicket, let store else { return }
        do {
            let launch = try store.update { state in
                let launch = state.consumeActivationTicket(id, at: Date())
                if launch != nil { state.hostIsForeground = true }
                return launch
            }
            pendingKeyboardTicket = nil
            guard let launch else { return }
            selectedTab = 0
            showSetup = false
            showKeyboardReturn = true
            needsKeyboardMicrophoneSettings = false
            if !synthetic {
                switch AVAudioApplication.shared.recordPermission {
                case .denied:
                    needsKeyboardMicrophoneSettings = true
                    await openDeviceSettings()
                    return
                case .undetermined:
                    let allowed = await AVAudioApplication.requestRecordPermission()
                    guard showKeyboardReturn else { return }
                    if !allowed { needsKeyboardMicrophoneSettings = true; return }
                default: break
                }
            }
            guard modelReady else { return }
            await activate()
            if state.phase == .ready { try await updateWhenAvailable(generation) { $0.keyboardLaunch = launch } }
        } catch { errorMessage = error.localizedDescription }
    }

    func openDeviceSettings() async {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        if !(await UIApplication.shared.open(url)) {
            errorMessage = "設定アプリの「アプリ」から「オトナの音声入力 こえのたね」を開いてください。"
        }
    }

    private func reload() throws { if let store { state = try store.read() } }
    func sceneChanged(_ phase: ScenePhase) {
        IOSPreparationTrace.step("scene." + String(describing: phase))
        guard phase != .inactive else { return }
        isForeground = phase == .active
        if isForeground, showKeyboardReturn, needsKeyboardMicrophoneSettings,
           AVAudioApplication.shared.recordPermission == .granted {
            needsKeyboardMicrophoneSettings = false
            if modelReady { Task { await activate() } }
        }
        try? update { $0.hostIsForeground = isForeground }
    }
    private func update(_ body: (inout SessionSnapshot) throws -> Void) throws {
        guard let store else { throw SharedStoreError.unavailable }
        // Return the committed snapshot under the same lock. A second read
        // could fail with busy after a successful write and lose the command.
        // Commit the newest recognition together with the next write, including Stop
        // or Cancel. A busy store leaves it pending for the next polling cycle.
        state = try store.update { value in
            if let pendingPreview, pendingPreview.requestID == value.request?.id {
                value.preview = pendingPreview.text
            }
            try body(&value)
            return value
        }
        pendingPreview = nil
    }

    // nextCommand has already removed the command from the shared queue.
    // Retry only the uncommitted write, in order, without blocking the main actor.
    private func updateWhenAvailable(_ token: UUID, _ body: (inout SessionSnapshot) throws -> Void) async throws {
        while generation == token {
            try Task.checkCancellation()
            do { try update(body); return }
            catch SharedStoreError.busy { try await Task.sleep(for: .milliseconds(40)) }
        }
        throw CancellationError()
    }

    private func poll() async {
        guard let store else { return }
        // Never refresh a dead microphone's heartbeat while its lock is busy.
        if pendingDisconnect != nil { flushDisconnect(); return }
        if pendingKeyboardTicket != nil { await activatePendingKeyboardTicket() }
        do {
            if state.sessionID != nil, state.phase != .listening, state.phase != .processing,
               let end = state.expiresAt, Date() >= end {
                disconnect(message: "マイクの待機時間が終了しました。必要なときに再開できます。")
                return
            }
            let now = Date()
            let heartbeatDue = state.sessionID != nil && now.timeIntervalSince(heartbeatAt) >= 0.4
            // Peak over one poll interval so short syllables survive the keyboard's 10 Hz refresh.
            // Avoid a shared-store write for every audio buffer while Stop is waiting.
            let peak = pendingPeak
            if heartbeatDue || pendingPreview != nil || (peak != nil && peak?.level != state.level) {
                try update {
                    if let peak, $0.phase == .listening, $0.request?.id == peak.requestID {
                        $0.level = peak.level
                    }
                    if heartbeatDue {
                        $0.refreshHeartbeat(at: now)
                        $0.hostIsForeground = isForeground
                    }
                }
                if heartbeatDue { heartbeatAt = now }
            }
            pendingPeak = nil
            if let command = try store.nextCommand(at: Date()) {
                IOSPreparationTrace.step("command." + command.kind.rawValue)
                switch command.kind {
                case .activate:
                    selectedTab = 0
                    showKeyboardReturn = command.keyboardLaunch != nil
                    await activate()
                    if state.phase == .ready, let launch = command.keyboardLaunch {
                        try await updateWhenAvailable(generation) { $0.keyboardLaunch = launch }
                    }
                case .start:
                    if let request = command.request { await start(request, token: generation) }
                case .lineBreak:
                    guard state.phase == .listening, let owner = command.request, owner.id == state.request?.id,
                          owner.focusID == state.request?.focusID, owner.documentID == state.request?.documentID else { break }
                    if synthetic {
                        syntheticParagraphs.append("")
                        #if DEBUG && targetEnvironment(simulator)
                        if ProcessInfo.processInfo.arguments.contains("--line-break-fixture"), syntheticParagraphs.count == 2 {
                            syntheticParagraphs[1] = "次の予定を確認します。"
                        }
                        #endif
                        pendingPreview = (owner.id, syntheticParagraphs.joined(separator: "\n"))
                    } else if let active {
                        let preview = active.insertLineBreak(at: command.createdAt)
                        pendingPreview = (owner.id, preview)
                    }
                case .stop:
                    if let request = command.request, state.request?.id == request.id { finish() }
                case .cancel:
                    if let request = command.request, state.request?.id == request.id {
                        await cancel(preservingPreview: command.preservePreview == true)
                    } else if command.preservePreview == false, let id = command.request?.id {
                        // Finalization may have won the race with explicit discard.
                        try await updateWhenAvailable(generation) { _ = $0.takeRetainedDraft(id) }
                    }
                case .disconnect: disconnect()
                case .showSettings: selectedTab = 4
                }
            }
            try reload()
            if let trace = state.keyboardHandoffTrace, trace != lastHandoffTrace {
                lastHandoffTrace = trace
                IOSPreparationTrace.step("handoff." + trace)
            }
            if let delivery = state.delivery {
                let key = delivery.id.uuidString + delivery.status.rawValue
                if key != lastDeliveryTrace {
                    lastDeliveryTrace = key
                    IOSPreparationTrace.step("delivery." + delivery.status.rawValue + ".characters=" + String(delivery.text.count))
                }
            }
        } catch SharedStoreError.busy { }
        catch is CancellationError { }
        catch { errorMessage = error.localizedDescription }
    }

    func activate() async {
        guard !activating, pendingDisconnect == nil else { return }
        if state.isLive(at: Date()), state.phase != .failed { return }
        guard modelReady else { errorMessage = missingModelText; return }
        activating = true; defer { activating = false }
        let token = UUID(); generation = token
        do {
            try await updateWhenAvailable(token) { $0.activate(at: Date()) }
            // A real device still needs the ordinary microphone standby session
            // while the host app is in the background. Synthetic dictation drops
            // those buffers and exercises only the keyboard delivery path.
            #if targetEnvironment(simulator)
            if !synthetic { try await microphone.activate(allowHaptics: recordingHaptics) }
            #else
            if !syntheticUI { try await microphone.activate(allowHaptics: recordingHaptics) }
            #endif
            if !synthetic {
                let capture = try await makePrepared()
                guard generation == token else { capture.cancel(); return }
                prepared = capture
            }
            guard generation == token else { return }
            if !synthetic { microphone.standby() }
            try await updateWhenAvailable(token) { $0.phase = .ready; $0.heartbeat = Date() }
        } catch {
            guard generation == token else { return }
            disconnect(); errorMessage = error.localizedDescription
        }
    }

    private func makePrepared() async throws -> OnDeviceCapture {
        try await OnDeviceCapture.prepare(using: speechEngine, apple: state.settings.speechChoiceMode == .apple,
            vocabulary: TextPipeline.recognitionVocabulary(state.settings.dictionary, includingReadings: true),
            automaticParagraphs: UIDevice.current.userInterfaceIdiom == .pad || state.settings.phoneAutomaticParagraphs)
    }

    func startLocal(benchmark: BenchmarkPhrase? = nil) {
        guard let sessionID = state.sessionID else { return }
        let request = CaptureRequest(id: UUID(), sessionID: sessionID, focusID: UUID(),
                                     documentID: "local-app", startedAt: Date(), benchmarkID: benchmark?.id, audioStartHostTime: mach_absolute_time())
        let token = generation
        Task { await start(request, token: token) }
    }

    private func start(_ request: CaptureRequest, token: UUID) async {
        guard pendingDisconnect == nil else { return }
        do {
            var accepted = false
            try await updateWhenAvailable(token) { value in
                accepted = value.begin(request, at: Date())
                if !accepted && value.request?.id != request.id { value.finishWithoutDelivery(request.id) }
                if accepted && !synthetic && prepared == nil {
                    value.finishWithoutDelivery(request.id)
                    value.phase = .preparing
                }
            }
            IOSPreparationTrace.step(accepted ? "capture.accepted" : "capture.rejected")
            guard accepted else { return }
            if synthetic {
                syntheticParagraphs = [syntheticPhrase]
                pendingPreview = (request.id, syntheticPhrase)
                return
            }
            guard let capture = prepared else { await rewarm(token: token); return }
            prepared = nil; active = capture
            capture.onPreview = { [weak self] text in
                guard let self, self.state.request?.id == request.id else { return }
                self.pendingPreview = (request.id, text)
            }
            capture.onLevel = { [weak self] level in
                guard let self, self.state.phase == .listening, self.state.request?.id == request.id else { return }
                let previous = self.pendingPeak
                let peak = previous?.requestID == request.id ? previous?.level ?? 0 : 0
                self.pendingPeak = (request.id, max(peak, level))
            }
            capture.onFailure = { [weak self] error in
                guard let self, self.state.request?.id == request.id, self.state.phase == .listening else { return }
                self.disconnect(message: error.localizedDescription)
            }
            microphone.attach(capture, from: request.audioStartHostTime)
        } catch is CancellationError { }
        catch { errorMessage = error.localizedDescription }
    }

    func finish() {
        guard var request = state.request, state.phase == .listening,
              pendingDisconnect == nil, finishing == nil else { return }
        request.stoppedAt = Date()
        let token = generation
        // Detach immediately even if the keyboard is still writing its snapshot.
        showKeyboardReturn = false
        microphone.attach(nil)
        let capture = active; active = nil
        processingCapture = capture
        finishing = Task { [weak self, capture] in
            guard let self else { return }
            defer { if self.generation == token { self.finishing = nil; self.processingCapture = nil } }
            do {
                try await self.updateWhenAvailable(token) { value in
                    guard value.sessionID == request.sessionID, value.request?.id == request.id,
                          value.phase == .listening else { throw CancellationError() }
                    value.request = request; value.phase = .processing; value.level = 0
                }
                let paragraphs: [String]
                if self.synthetic { paragraphs = self.syntheticParagraphs }
                else { paragraphs = try await capture?.finish() ?? [] }
                let raw = paragraphs.joined(separator: "\n")
                IOSPreparationTrace.step("recognition.finished.characters=" + String(raw.count))
                let finalized = Date()
                guard !Task.isCancelled, self.generation == token, self.state.request?.id == request.id else { return }
                let dictionary = self.state.settings.dictionary
                let apple = self.state.settings.speechChoiceMode == .apple
                var lines = paragraphs.map {
                    TextPipeline.process(apple ? $0 : PhoneSentenceJoin.repair($0), entries: dictionary, removeFillers: self.state.settings.removeFillers)
                }
                let refinementStart = Date()
                var refined = false
                #if DEBUG && targetEnvironment(simulator)
                if self.synthetic && ProcessInfo.processInfo.arguments.contains("--slow-finalization") {
                    try await Task.sleep(for: .seconds(4))
                }
                #endif
                if self.state.settings.aiConversion, !apple || OnDeviceRefiner.available {
                    let protected = Set(dictionary.map(\.written))
                    for i in lines.indices where !lines[i].isEmpty {
                        let original = lines[i]
                        let candidate: String?
                        if apple { candidate = try? await OnDeviceRefiner.refine(original) }
                        else { candidate = LocalPunctuationModel.refine(original, preserving: protected) }
                        guard !Task.isCancelled, self.state.request?.id == request.id else { return }
                        if let candidate, candidate != original,
                           candidate.filter({ !"、。".contains($0) && !$0.isWhitespace }) == original.filter({ !"、。".contains($0) && !$0.isWhitespace }),
                           TextPipeline.acceptsRefinement(original: original, candidate: candidate, dictionary: dictionary) {
                            lines[i] = candidate
                            refined = true
                        }
                    }
                }
                let text = lines.joined(separator: "\n")
                let finished = Date()
                let metrics = DictationMetrics(speechSeconds: max(0, request.stoppedAt!.timeIntervalSince(request.startedAt)),
                    finalizationMilliseconds: max(0, finalized.timeIntervalSince(request.stoppedAt!) * 1000),
                    refinementMilliseconds: refined ? finished.timeIntervalSince(refinementStart) * 1000 : 0,
                    firstPreviewMilliseconds: capture?.previewMilliseconds, refinementApplied: refined)
                guard self.generation == token, self.state.request?.id == request.id else { return }
                try await self.updateWhenAvailable(token) { value in
                    guard value.sessionID == request.sessionID, value.request?.id == request.id else { throw CancellationError() }
                    if text.isEmpty { value.finishWithoutDelivery(request.id, preservingPreview: true) }
                    else {
                        let delivery = TextDelivery(request: request, text: text, metrics: metrics, createdAt: finished)
                        guard value.publish(delivery) else { return }
                        if let phrase = BenchmarkPhrase.corpus.first(where: { $0.id == request.benchmarkID }) {
                            value.benchmarks.insert(.init(id: request.id, phraseID: phrase.id, reference: phrase.text,
                                recognized: raw, finalText: text,
                                rawCharacterErrorRate: TextAccuracy.characterErrorRate(reference: phrase.text, candidate: raw),
                                finalCharacterErrorRate: TextAccuracy.characterErrorRate(reference: phrase.text, candidate: text),
                                metrics: metrics, date: finished), at: 0)
                            value.benchmarks = Array(value.benchmarks.prefix(50))
                        }
                    }
                }
                await self.rewarm(token: token)
            } catch {
                guard self.generation == token, self.state.request?.id == request.id else { return }
                if case DictationFailure.noSpeech = error { /* No text to deliver. */ }
                else if !(error is CancellationError) { self.errorMessage = error.localizedDescription }
                await self.endRequest(request, token: token, preservingPreview: true)
            }
        }
    }

    func cancel(preservingPreview: Bool = false) async {
        guard let request = state.request, pendingDisconnect == nil else { return }
        finishing?.cancel(); finishing = nil; microphone.attach(nil); active?.cancel(); active = nil
        processingCapture?.cancel(); processingCapture = nil
        let token = UUID(); generation = token
        await endRequest(request, token: token, preservingPreview: preservingPreview)
    }

    private func endRequest(_ request: CaptureRequest, token: UUID, preservingPreview: Bool) async {
        do {
            try await updateWhenAvailable(token) { value in
                guard value.sessionID == request.sessionID, value.request?.id == request.id else { throw CancellationError() }
                value.finishWithoutDelivery(request.id, preservingPreview: preservingPreview)
                value.phase = .preparing
            }
            await rewarm(token: token)
        } catch is CancellationError { }
        catch { disconnect(message: error.localizedDescription) }
    }

    private func rewarm(token: UUID? = nil) async {
        let token = token ?? generation
        guard state.sessionID != nil else { return }
        do {
            if !synthetic {
                let capture = try await makePrepared()
                guard generation == token, state.sessionID != nil else { capture.cancel(); return }
                prepared?.cancel(); prepared = capture
            }
            guard generation == token, state.sessionID != nil else { return }
            if !synthetic { microphone.standby() }
            try await updateWhenAvailable(token) { $0.phase = .ready; $0.heartbeat = Date() }
        } catch {
            guard generation == token else { return }
            disconnect(); errorMessage = error.localizedDescription
        }
    }

    func disconnect(message: String = "") {
        needsKeyboardMicrophoneSettings = false
        showKeyboardReturn = false
        generation = UUID(); finishing?.cancel(); finishing = nil
        microphone.attach(nil); active?.cancel(); prepared?.cancel(); active = nil; prepared = nil
        processingCapture?.cancel(); processingCapture = nil
        microphone.deactivate()
        // Drop the weights once the last in-flight request exits. A subsequent activation
        // owns a new instance, so a delayed cancellation cannot unload its recognizer.
        speechEngine = PhoneParakeet()
        pendingDisconnect = (state.sessionID, message)
        flushDisconnect()
    }

    private func flushDisconnect() {
        guard let pendingDisconnect else { return }
        do {
            try update { value in
                guard value.sessionID == pendingDisconnect.sessionID else { return }
                value.disconnect(message: pendingDisconnect.message)
            }
            self.pendingDisconnect = nil
        } catch SharedStoreError.busy {
            // The next poll retries without announcing the old session as live.
        } catch { errorMessage = error.localizedDescription }
    }

    // Keyboard preferences do not require restarting the speech recognizer.
    private var recordingHaptics: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && state.settings.phoneHaptics != .off
    }
    func setPhoneHaptics(_ level: PhoneHaptics) {
        updateKeyboardSettings { $0.phoneHaptics = level }
        if state.sessionID != nil { microphone.setRecordingHaptics(recordingHaptics) }
    }

    func setPhoneFlickBarModes(_ modes: [PhoneFlickBarMode]) {
        updateKeyboardSettings { $0.phoneFlickBarModes = modes }
    }

    func updateKeyboardSettings(_ change: (inout LocalSettings) -> Void) {
        do { try update { change(&$0.settings) } }
        catch { errorMessage = error.localizedDescription }
    }

    func updateSettings(_ change: (inout LocalSettings) -> Void) {
        do {
            try update { change(&$0.settings) }
            if state.phase == .ready {
                try update { $0.phase = .preparing }
                Task { await rewarm() }
            }
        } catch { errorMessage = error.localizedDescription }
    }
    func copyRetainedDraft(_ id: UUID) {
        do {
            var draft: RetainedDraft?
            try update { draft = $0.takeRetainedDraft(id) }
            if let draft { UIPasteboard.general.string = draft.text }
        } catch { errorMessage = error.localizedDescription }
    }
    func discardRetainedDraft(_ id: UUID) {
        do { try update { _ = $0.takeRetainedDraft(id) } }
        catch { errorMessage = error.localizedDescription }
    }
    func clearHistory() { do { try update { $0.history = [] } } catch { errorMessage = error.localizedDescription } }
    func clearBenchmarks() { do { try update { $0.benchmarks = [] } } catch { errorMessage = error.localizedDescription } }
    func exportBenchmarkReport() -> String {
        struct Report: Encodable {
            var appVersion: String; var osVersion: String; var scope: String; var results: [BenchmarkResult]
        }
        let report = Report(appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            osVersion: UIDevice.current.systemVersion,
            scope: "本体内で読んだ指定文の認識精度・確定時間。認識結果を含みます。実際の他アプリへの入力時間は入力履歴の数値で別に確認します。",
            results: state.benchmarks)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return (try? String(decoding: encoder.encode(report), as: UTF8.self)) ?? ""
    }
}
