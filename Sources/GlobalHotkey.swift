import Carbon
import AppKit
import SwiftUI
import ApplicationServices

@MainActor final class FnKeyMonitor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var state = FnKeyState()
    private let secureInputEnabled: () -> Bool
    private var inputProtected = false
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    var onInterrupted: (() -> Void)?
    var onKeyboardChord: (() -> Void)?
    var onInputProtectionChanged: ((Bool) -> Void)?

    init(secureInputEnabled: @escaping () -> Bool = { IsSecureEventInputEnabled() }) {
        self.secureInputEnabled = secureInputEnabled
    }

    // macOS may withhold every key event, including the release that ends a hold.
    // The regular readiness refresh must observe protection even with no events.
    @discardableResult func refreshInputProtection() -> Bool {
        let active = secureInputEnabled()
        if active != inputProtected {
            inputProtected = active
            if active { interruptHold() }
            onInputProtectionChanged?(active)
        }
        return active
    }

    private func interruptHold() {
        let eventHold = state.reset()
        #if APP_STORE
        let pollingHold = sampledHold.recording
        sampledHold = SampledFnHold()
        if eventHold || pollingHold { onInterrupted?() }
        #else
        if eventHold { onInterrupted?() }
        #endif
    }
    #if APP_STORE
    private var modifierTimer: Timer?
    private var sampledHold = SampledFnHold()

    // A completed keystroke before the Fn transition is not an Fn chord.
    // Only aggregate event ages are needed; no key code or text is read.
    private func typingEndedBeforeFn() -> Bool {
        let flagsAge = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged)
        let upAge = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyUp)
        let downAge = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        return flagsAge < upAge && upAge < downAge
    }

    nonisolated private static func arrowHeld() -> Bool {
        (CGKeyCode(kVK_LeftArrow)...CGKeyCode(kVK_UpArrow)).contains {
            CGEventSource.keyState(.combinedSessionState, key: $0)
        }
    }

    func sampleModifiers(readFlags: () -> CGEventFlags = { CGEventSource.flagsState(.combinedSessionState) },
                         arrowHeld: () -> Bool = { FnKeyMonitor.arrowHeld() },
                         readKeyDownCount: () -> UInt32 = { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }) {
        guard !refreshInputProtection() else { return }
        let flags = readFlags()
        // Cursor keys can carry a synthetic Fn flag, even across repeated polls.
        let fn = flags.contains(.maskSecondaryFn)
        let cursorKey = fn && (flags.contains(.maskNumericPad) || arrowHeld())
        let action = sampledHold.sample(
            fn: fn,
            otherModifier: cursorKey || !flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate]).isEmpty,
            keyDownCount: readKeyDownCount(),
            typingEndedBeforeFn: typingEndedBeforeFn())
        switch action {
        case .pressed: onPress?()
        case .released: onRelease?()
        case .keyboardChord: onKeyboardChord?()
        case nil: break
        }
    }
    #endif

    @discardableResult func start() -> Bool {
        refreshInputProtection()
        #if APP_STORE
        // With Input Monitoring, flagsChanged preserves the ordering between typing
        // and Fn. Keep polling available on Macs with only paste permission.
        let canListen = InputAccess.canListen
        if !canListen, tap != nil { stop() }
        if let tap, CGEvent.tapIsEnabled(tap: tap) { return true }
        if canListen && !sampledHold.recording && startEventTap() {
            modifierTimer?.invalidate()
            modifierTimer = nil
            sampledHold = SampledFnHold()
            return true
        }
        guard InputAccess.canPaste else {
            stop()
            return false
        }
        if modifierTimer == nil {
            sampleModifiers()
            let timer = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sampleModifiers() }
            }
            timer.tolerance = 0.002
            RunLoop.main.add(timer, forMode: .common)
            modifierTimer = timer
        }
        return true
        #else
        return startEventTap()
        #endif
    }

    private func startEventTap() -> Bool {
        if let tap {
            if CGEvent.tapIsEnabled(tap: tap) { return true }
            stop() // Discard the stale port and establish a fresh event stream.
        }
        // Do not trigger an OS permission prompt on launch; the setup button does that.
        guard InputAccess.canListen else { return false }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue) | (CGEventMask(1) << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                         options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<FnKeyMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.receive(type: type, event: event) }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { return false }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func receive(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            refreshInputProtection()
            interruptHold()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard !refreshInputProtection() else { return }
        if type == .keyDown {
            // Observe only whether a key was pressed during Fn. Never extract typed text or its key code.
            if state.usedWithKey() == .keyboardChord { onKeyboardChord?() }
            return
        }
        guard type == .flagsChanged else { return }
        let flags = event.flags
        let other = !flags.intersection([.maskNumericPad, .maskCommand, .maskShift, .maskControl, .maskAlternate]).isEmpty
        switch state.update(keyCode: event.getIntegerValueField(.keyboardEventKeycode),
                            fnDown: flags.contains(.maskSecondaryFn), otherModifiers: other) {
        case .pressed: onPress?()
        case .released: onRelease?()
        case .keyboardChord: onKeyboardChord?()
        case nil: break
        }
    }

    func stop() {
        #if APP_STORE
        modifierTimer?.invalidate()
        modifierTimer = nil
        #endif
        interruptHold()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil; tap = nil
    }
}

@MainActor final class GlobalHotkey {
    private var modifierTap: CFMachPort?
    private var modifierSource: CFRunLoopSource?
    private var modifierState = ModifierShortcutState()

    private func startModifierShortcut() -> Bool {
        guard InputAccess.canListen else { return false }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue) | (CGEventMask(1) << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { hotkey.receiveModifier(type: type, event: event) }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { return false }
        modifierTap = tap; modifierSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func receiveModifier(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            modifierState.reset()
            if let modifierTap { CGEvent.tapEnable(tap: modifierTap, enable: true) }
            return
        }
        guard type == .flagsChanged || type == .keyDown else { return }
        let flags = event.flags
        if modifierState.update(control: flags.contains(.maskControl), command: flags.contains(.maskCommand),
            otherModifiers: !flags.intersection([.maskShift, .maskAlternate, .maskSecondaryFn]).isEmpty,
            keyDown: type == .keyDown) { onPress?() }
    }

    private func stopModifierShortcut() {
        if let modifierSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), modifierSource, .commonModes) }
        if let modifierTap { CFMachPortInvalidate(modifierTap) }
        modifierTap = nil; modifierSource = nil; modifierState.reset()
    }

    func refreshModifierShortcut(choice: Int) -> Bool {
        guard choice == 3 else { return true }
        if let modifierTap, CGEvent.tapIsEnabled(tap: modifierTap) { return true }
        stopModifierShortcut()
        return startModifierShortcut()
    }

    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var onPress: (() -> Void)?

    init() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotkey.onPress?() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(choice: Int) -> Bool {
        stopModifierShortcut()
        if let reference { UnregisterEventHotKey(reference); self.reference = nil }
        if choice == 3 { return startModifierShortcut() }
        let modifiers = [controlKey | optionKey, cmdKey | shiftKey, controlKey | shiftKey]
        let id = EventHotKeyID(signature: 0x4B4F454E, id: 1)
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(modifiers[min(max(choice, 0), 2)]), id,
                                  GetApplicationEventTarget(), 0, &reference) == noErr
    }

    func unregister() {
        stopModifierShortcut()
        if let reference { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        reference = nil; handler = nil
    }
}

@MainActor final class RecordingHUD {
    private let panel: NSPanel
    private var noticeVisible = false
    private var noticeTimer: Timer?
    init(model: AppModel) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 54),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: HUDView(model: model))
    }
    private func display(width: CGFloat, height: CGFloat) {
        panel.setContentSize(NSSize(width: width, height: height))
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.minY + 32))
        }
        panel.orderFrontRegardless()
    }
    func show() {
        noticeTimer?.invalidate(); noticeTimer = nil; noticeVisible = false
        display(width: 300, height: 54)
    }
    func showNotice() {
        noticeTimer?.invalidate(); noticeVisible = true
        display(width: 420, height: 54)
        noticeTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }
    func hideRecording() { if !noticeVisible { hide() } }
    func hide() { noticeTimer?.invalidate(); noticeTimer = nil; noticeVisible = false; panel.orderOut(nil) }
}

struct HUDView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Group {
            if !model.backgroundNotice.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle").foregroundStyle(Color.mint)
                    Text(model.backgroundNotice).font(.system(size: 11)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Button("開く") { model.hud?.hide(); model.selectedTab = "入力"; model.showWindow() }
                        .buttonStyle(.borderless).font(.system(size: 11))
                    Button { model.hud?.hide() } label: { Image(systemName: "xmark").font(.system(size: 10)) }
                        .buttonStyle(.borderless).help("閉じる")
                }.padding(.horizontal, 12).padding(.vertical, 8).frame(width: 420, height: 54)
            } else {
                HStack(spacing: 12) {
                    if model.phase == .recording {
                        HStack(spacing: 2) {
                            ForEach(0..<5) { index in
                                let peak = CGFloat(22 - 5 * abs(2 - index))
                                Capsule().fill(Color.mint).frame(width: 3, height: 3 + peak * model.level)
                            }
                        }.frame(width: 25, height: 26)
                            .accessibilityLabel("マイク入力レベル")
                            .accessibilityValue(Text("\(Int(model.level * 100))パーセント"))
                    }
                    else { ProgressView().controlSize(.small) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.phase == .recording ? "聞き取り中  \(model.duration)" : model.phase.title).font(.system(size: 13, weight: .semibold))
                        Text(model.phase == .recording ? (model.playbackMuteFailed ? "この出力先では再生音を消せません" : model.recordingFromFn ? "Fn を離すと確定します" : "\(model.shortcutLabel) で終了") : "Macの中で処理しています").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.phase == .recording {
                        Button { model.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 12)) }
                            .buttonStyle(.borderless).help("聞き取りを終了")
                    }
                }.padding(12).frame(width: 300, height: 54)
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15)))
    }
}
