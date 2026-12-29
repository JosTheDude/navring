import Foundation

struct CommandKeyState: Equatable, Sendable {
    var left: Bool
    var right: Bool

    var both: Bool { left && right }
    static let none = CommandKeyState(left: false, right: false)
}

enum CleanKeyboardInputKind: Equatable, Sendable {
    case keyDown
    case keyUp
    case flagsChanged
    case systemDefined
    case pointer
    case other
}

enum CleanKeyboardDecision: Equatable, Sendable {
    case pass
    case swallow
    case unlock
}

struct CleanKeyboardConfiguration: Equatable, Sendable {
    static let hardLimit: TimeInterval = 15 * 60
    /// Seconds that only ever move forward, sleep included. Changing the Mac's date must not extend the lock.
    static func clock() -> TimeInterval { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }
    static let unlockHold: TimeInterval = 1

    var duration: TimeInterval
    var lockPointer: Bool
    /// The mouse and trackpad come back sooner than the keys, so there is always a second way out.
    var pointerDuration: TimeInterval = 60

    static let `default` = CleanKeyboardConfiguration(duration: 5 * 60, lockPointer: true)
}

/// Pure swallow/pass/unlock logic. Time is always supplied by the caller, so tests control the clock
/// and no test or snapshot ever has to create a real event tap.
struct CleanKeyboardMachine: Equatable, Sendable {
    private(set) var isLocked = false
    private(set) var endAt: TimeInterval = 0
    private var pointerEndAt: TimeInterval = 0
    private var leftCommand = false
    private var rightCommand = false
    private var bothCommandsSince: TimeInterval?
    private var commandGestureCanArm = false

    mutating func start(configuration: CleanKeyboardConfiguration, at now: TimeInterval, initialCommands: CommandKeyState = .none) {
        isLocked = true
        endAt = now + min(configuration.duration, CleanKeyboardConfiguration.hardLimit)
        pointerEndAt = configuration.lockPointer ? now + configuration.pointerDuration : now
        leftCommand = initialCommands.left
        rightCommand = initialCommands.right
        bothCommandsSince = nil
        commandGestureCanArm = !initialCommands.both
    }

    mutating func stop() {
        isLocked = false
        bothCommandsSince = nil
    }

    mutating func handle(_ kind: CleanKeyboardInputKind, commands: CommandKeyState = .none, at now: TimeInterval) -> CleanKeyboardDecision {
        guard isLocked else { return .pass }
        if now >= endAt {
            stop()
            return .unlock
        }
        // Before the update too: letting go after a full second must count, even when no timer noticed the hold.
        if unlockIfCommandHoldComplete(at: now) { return .unlock }
        updateCommands(commands, at: now)
        switch kind {
        case .keyDown, .keyUp, .flagsChanged, .systemDefined:
            return .swallow
        case .pointer:
            return pointerLocked(at: now) ? .swallow : .pass
        case .other:
            return .pass
        }
    }

    mutating func expireIfNeeded(at now: TimeInterval) -> Bool {
        guard isLocked, now >= endAt else { return false }
        stop()
        return true
    }

    mutating func unlockIfCommandHoldComplete(at now: TimeInterval) -> Bool {
        guard isLocked, let since = bothCommandsSince, now - since >= CleanKeyboardConfiguration.unlockHold else { return false }
        stop()
        return true
    }

    func expires(at now: TimeInterval) -> Bool {
        isLocked && now >= endAt
    }

    func pointerLocked(at now: TimeInterval) -> Bool {
        isLocked && now < pointerEndAt
    }

    func remaining(at now: TimeInterval) -> TimeInterval {
        isLocked ? max(0, endAt - now) : 0
    }

    private mutating func updateCommands(_ state: CommandKeyState, at now: TimeInterval) {
        let wasBoth = leftCommand && rightCommand
        leftCommand = state.left
        rightCommand = state.right
        let both = state.both
        if !both {
            commandGestureCanArm = true
            bothCommandsSince = nil
        } else if !wasBoth, commandGestureCanArm {
            bothCommandsSince = now
        }
    }
}
