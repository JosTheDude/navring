import ApplicationServices
import AppKit
import Carbon
import SwiftUI

private func cleanKeyboardTapCallback(proxy: CGEventTapProxy,
                                      type: CGEventType,
                                      event: CGEvent,
                                      refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let bridge = Unmanaged<CleanKeyboardTapBridge>.fromOpaque(refcon).takeUnretainedValue()
    let decision = bridge.engine.decision(for: type, event: event, at: CleanKeyboardConfiguration.clock())
    // Swallowing the event that completes the unlock gesture is deliberate: all earlier Command-key
    // transitions were swallowed too, so passing only this one could leave apps with a partial modifier change.
    return decision == .pass ? Unmanaged.passUnretained(event) : nil
}

final class CleanKeyboardTapBridge: @unchecked Sendable {
    let engine = CleanKeyboardTapEngine()
}

@MainActor final class CleanKeyboardController: ObservableObject {
    static let shared = CleanKeyboardController()

    @Published private(set) var isLocked = false
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var secureInputActive = false

    private var bridge: CleanKeyboardTapBridge?
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    var configuredDuration: TimeInterval {
        let stored = UserDefaults.standard.double(forKey: "keyboard.duration")
        return stored == 0 ? CleanKeyboardConfiguration.default.duration : stored
    }

    var configuredPointerLock: Bool {
        UserDefaults.standard.object(forKey: "keyboard.lockPointer") as? Bool ?? true
    }

    var configuredPointerDuration: TimeInterval {
        let stored = UserDefaults.standard.double(forKey: "keyboard.pointerDuration")
        return stored == 0 ? 60 : min(stored, 120)
    }

    var accessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    func toggle() {
        isLocked ? stopLocking(reason: .stopped) : startLocking()
    }

    func startLocking(duration: TimeInterval? = nil) {
        guard !isLocked else { return }
        guard accessibilityTrusted else {
            showPermissionWindow()
            return
        }

        let configuration = CleanKeyboardConfiguration(
            duration: duration ?? configuredDuration,
            lockPointer: configuredPointerLock,
            pointerDuration: configuredPointerDuration
        )
        secureInputActive = IsSecureEventInputEnabled()
        let bridge = CleanKeyboardTapBridge()
        let endHandler: @Sendable (CleanKeyboardEndReason) -> Void = { [weak self] reason in
            DispatchQueue.main.async {
                self?.finishLocking(reason: reason)
            }
        }

        // A session event tap is owned by this process and dies with it; even a crash cannot
        // leave the user's keyboard or pointer locked after Navring is gone.
        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask(lockPointer: configuration.lockPointer),
            callback: cleanKeyboardTapCallback,
            userInfo: Unmanaged.passUnretained(bridge).toOpaque()
        ) else {
            Jobs.fail("The keyboard could not be locked. Check Accessibility permission for Navring")
            return
        }
        guard let source = CFMachPortCreateRunLoopSource(nil, createdTap, 0) else {
            CFMachPortInvalidate(createdTap)
            Jobs.fail("The keyboard could not be locked because the event tap could not be installed")
            return
        }

        let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
        let commands = CommandKeyState(
            left: flags & UInt64(CommandDeviceMask.left) != 0,
            right: flags & UInt64(CommandDeviceMask.right) != 0
        )
        let now = CleanKeyboardConfiguration.clock()
        bridge.engine.start(configuration: configuration, at: now, initialCommands: commands, onEnd: endHandler)

        self.bridge = bridge
        tap = createdTap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: createdTap, enable: true)
        isLocked = true
        remaining = min(configuration.duration, CleanKeyboardConfiguration.hardLimit)
        CleanKeyboardOverlayController.shared.show(
            remaining: remaining,
            lockPointer: configuration.lockPointer,
            secureInputWarning: secureInputActive
        )
        if secureInputActive {
            Jobs.note("Secure input is active", detail: "Another app can bypass part of the keyboard lock until secure input ends")
        }
        startTimer()
        observeSystemEndEvents()
    }

    func stopLocking(reason: CleanKeyboardEndReason = .stopped) {
        bridge?.engine.stop(reason: reason)
        finishLocking(reason: reason)
    }

    func stopForModuleStop() {
        stopLocking(reason: .stopped)
    }

    private func finishLocking(reason: CleanKeyboardEndReason) {
        guard isLocked || tap != nil else { return }
        timer?.invalidate()
        timer = nil
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }
        self.tap = nil
        self.runLoopSource = nil
        bridge = nil
        removeSystemObservers()
        isLocked = false
        remaining = 0
        CleanKeyboardOverlayController.shared.hide()
        if reason == .tapDisabled {
            Jobs.note("Keyboard lock ended", detail: "macOS disabled the event tap")
        }
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard isLocked, let bridge else { return }
        let now = CleanKeyboardConfiguration.clock()
        _ = bridge.engine.unlockIfCommandHoldComplete(at: now)
        _ = bridge.engine.expireIfNeeded(at: now)
        remaining = bridge.engine.remaining(at: now)
        CleanKeyboardOverlayController.shared.update(remaining: remaining, lockPointer: bridge.engine.pointerLocked(at: now))
    }

    private func observeSystemEndEvents() {
        removeSystemObservers()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            observers.append(workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.stopLocking(reason: .displaySleep) }
            })
        }
        let distributed = DistributedNotificationCenter.default()
        observers.append(distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stopLocking(reason: .screenLocked) }
        })
    }

    private func removeSystemObservers() {
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        observers.removeAll()
    }

    private func showPermissionWindow() {
        ToolWindow.show("Clean keyboard", size: CGSize(width: 420, height: 232), resizable: false) {
            KeyboardPermissionView(openSettings: Self.openAccessibilitySettings)
        }
    }

    static func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    nonisolated static func eventMask(lockPointer: Bool) -> CGEventMask {
        var types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        if lockPointer {
            types += [
                .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                .otherMouseDown, .otherMouseUp, .mouseMoved, .leftMouseDragged,
                .rightMouseDragged, .otherMouseDragged, .scrollWheel,
            ]
        }
        var mask = types.reduce(CGEventMask(0)) { partial, type in
            partial | (CGEventMask(1) << type.rawValue)
        }
        // CGEventType omits AppKit's system-defined event (14), but media keys arrive with that
        // event number and event taps can still mask it by shifting the raw value directly.
        mask |= CGEventMask(1) << CleanKeyboardTapEngine.systemDefinedRawValue
        if lockPointer {
            for rawValue in CleanKeyboardTapEngine.trackpadGestureRawValues {
                mask |= CGEventMask(1) << rawValue
            }
        }
        return mask
    }
}
