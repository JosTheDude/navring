import CoreGraphics
import Foundation

enum CleanKeyboardEndReason: Equatable, Sendable {
    case unlocked
    case expired
    case tapDisabled
    case displaySleep
    case screenLocked
    case stopped
    case permissionMissing
}

enum CommandDeviceMask {
    // Device-dependent bits from IOLLEvent.h. The device-independent Command bit cannot tell left
    // from right, but these two bits can.
    static let left: UInt64 = 0x00000008
    static let right: UInt64 = 0x00000010
}

/// Thread-safe adapter around the pure machine. The event-tap callback must decide synchronously,
/// before returning the event or nil, so this state cannot hop onto the main actor first.
final class CleanKeyboardTapEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var machine = CleanKeyboardMachine()
    private var onEnd: (@Sendable (CleanKeyboardEndReason) -> Void)?

    var isLocked: Bool {
        lock.lock()
        defer { lock.unlock() }
        return machine.isLocked
    }

    func start(configuration: CleanKeyboardConfiguration,
               at now: TimeInterval,
               initialCommands: CommandKeyState,
               onEnd: @escaping @Sendable (CleanKeyboardEndReason) -> Void) {
        lock.lock()
        machine.start(configuration: configuration, at: now, initialCommands: initialCommands)
        self.onEnd = onEnd
        lock.unlock()
    }

    func stop(reason: CleanKeyboardEndReason) {
        _ = finish(reason: reason) { machine in
            guard machine.isLocked else { return false }
            machine.stop()
            return true
        }
    }

    func expireIfNeeded(at now: TimeInterval) -> Bool {
        finish(reason: .expired) { machine in
            machine.expireIfNeeded(at: now)
        }
    }

    func unlockIfCommandHoldComplete(at now: TimeInterval) -> Bool {
        finish(reason: .unlocked) { machine in
            machine.unlockIfCommandHoldComplete(at: now)
        }
    }

    func remaining(at now: TimeInterval) -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return machine.remaining(at: now)
    }

    func pointerLocked(at now: TimeInterval) -> Bool {
        withLockedMachine { $0.pointerLocked(at: now) }
    }

    func decision(for type: CGEventType, event: CGEvent, at now: TimeInterval) -> CleanKeyboardDecision {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stop(reason: .tapDisabled)
            return .pass
        }
        var finishedReason: CleanKeyboardEndReason?
        let decision: CleanKeyboardDecision = withLockedMachine { machine in
            let expiredBeforeEvent = machine.expires(at: now)
            let kind = Self.inputKind(for: type)
            let decision = machine.handle(kind, commands: Self.commands(from: event), at: now)
            if decision == .unlock {
                finishedReason = expiredBeforeEvent ? .expired : .unlocked
            }
            return decision
        }
        if let finishedReason {
            notifyEnd(finishedReason)
        }
        return decision
    }

    static func commands(from event: CGEvent) -> CommandKeyState {
        let raw = event.flags.rawValue
        return CommandKeyState(
            left: raw & UInt64(CommandDeviceMask.left) != 0,
            right: raw & UInt64(CommandDeviceMask.right) != 0
        )
    }

    static let systemDefinedRawValue: UInt32 = 14
    // NSEvent gesture values not present in CGEventType: rotate, begin/end gesture, gesture,
    // magnify, swipe, smart magnify, quick look, pressure, direct touch and change mode.
    static let trackpadGestureRawValues: [UInt32] = [18, 19, 20, 29, 30, 31, 32, 33, 34, 37, 38]

    static func inputKind(for type: CGEventType) -> CleanKeyboardInputKind {
        if type.rawValue == systemDefinedRawValue { return .systemDefined }
        if trackpadGestureRawValues.contains(type.rawValue) { return .pointer }
        switch type {
        case .keyDown: return .keyDown
        case .keyUp: return .keyUp
        case .flagsChanged: return .flagsChanged
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
             .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel:
            return .pointer
        default: return .other
        }
    }

    private func finish(reason: CleanKeyboardEndReason, _ body: (inout CleanKeyboardMachine) -> Bool) -> Bool {
        lock.lock()
        let didFinish = body(&machine)
        lock.unlock()
        if didFinish { notifyEnd(reason) }
        return didFinish
    }

    private func withLockedMachine<T>(_ body: (inout CleanKeyboardMachine) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&machine)
    }

    private func notifyEnd(_ reason: CleanKeyboardEndReason) {
        lock.lock()
        let callback = onEnd
        if callback != nil { onEnd = nil }
        lock.unlock()
        callback?(reason)
    }
}
