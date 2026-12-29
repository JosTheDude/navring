import Foundation

struct ModifierState: OptionSet, Hashable {
    let rawValue: Int

    static let function = ModifierState(rawValue: 1)
    static let control = ModifierState(rawValue: 2)
    static let option = ModifierState(rawValue: 4)
    static let shift = ModifierState(rawValue: 8)
    static let command = ModifierState(rawValue: 16)

    private static let names: [(ModifierState, String)] = [
        (.function, "fn"), (.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command"),
    ]

    /// Such as "Option + Command".
    var title: String { Self.names.filter { contains($0.0) }.map(\.1).joined(separator: " + ") }
    var count: Int { rawValue.nonzeroBitCount }
}

enum RingGestureInput {
    case mouseDown(at: TimeInterval)
    case mouseDragged(at: TimeInterval, point: CGPoint, pasteboardChanged: Bool)
    case mouseUp(at: TimeInterval)
    case modifiers(ModifierState, at: TimeInterval)
    case otherKeyDown
    case otherMouseDown
    case escape
    case tick(TimeInterval)
}

enum RingGestureEffect: Equatable {
    case openDragRing(CGPoint)
    case openStarter
    case finishStarter
    case cancelStarter
    case cancelRing
}

/// The keyboard/mouse part of the two gestures, with time injected so every transition is testable.
struct RingGestureMachine {
    var holdDelay: TimeInterval
    var dragKeys = RingShortcut.drag.defaultKeys
    var starterKeys = RingShortcut.starter.defaultKeys

    private var mouseIsDown = false
    private var dragActive = false
    private var dragRingOpen = false
    private var dragRingSuppressed = false
    private var starterHoldStartedAt: TimeInterval?
    private var starterRingOpen = false
    private var starterEffectSent = false
    private var modifiers: ModifierState = []

    init(holdDelay: TimeInterval = 0.55) {
        self.holdDelay = holdDelay
    }

    var isHoldingStarter: Bool {
        starterHoldStartedAt != nil && !starterRingOpen
    }

    mutating func ringClosed() {
        dragRingOpen = false
        // The key is often still held when a drag ring closes. Wait for a fresh press before opening another.
        dragRingSuppressed = dragActive
        starterRingOpen = false
        starterEffectSent = false
        starterHoldStartedAt = nil
    }

    mutating func handle(_ input: RingGestureInput) -> [RingGestureEffect] {
        switch input {
        case .mouseDown:
            mouseIsDown = true
            dragActive = false
            dragRingOpen = false
            dragRingSuppressed = false
            if starterHoldStartedAt != nil && !starterRingOpen {
                starterHoldStartedAt = nil
                starterEffectSent = false
                return [.cancelStarter]
            }
        case let .mouseDragged(at: _, point: point, pasteboardChanged: pasteboardChanged):
            if mouseIsDown && pasteboardChanged { dragActive = true }
            if dragActive && !dragRingOpen && !dragRingSuppressed && modifiers.isSuperset(of: dragKeys) {
                dragRingOpen = true
                return [.openDragRing(point)]
            }
        case .mouseUp:
            mouseIsDown = false
            dragActive = false
            dragRingSuppressed = false
        case let .modifiers(next, at):
            let previous = modifiers
            modifiers = next
            if !next.isSuperset(of: dragKeys) { dragRingSuppressed = false }
            if dragActive && !dragRingOpen && !dragRingSuppressed && next.isSuperset(of: dragKeys) {
                dragRingOpen = true
                return [.openDragRing(.zero)]
            }
            if next == starterKeys {
                // Only a fresh press counts. Polling repeats the same state, which must neither restart a cancelled
                // hold nor finish an open ring.
                if previous != starterKeys && !mouseIsDown && !dragActive && !starterRingOpen {
                    starterHoldStartedAt = at
                }
            } else if previous == starterKeys || starterHoldStartedAt != nil {
                if starterRingOpen {
                    starterRingOpen = false
                    starterHoldStartedAt = nil
                    starterEffectSent = false
                    // Some of the keys may already be up again: polling only sees the end result.
                    let extraModifier = !next.isSubset(of: starterKeys)
                    return [extraModifier ? .cancelRing : .finishStarter]
                }
                if starterHoldStartedAt != nil {
                    starterHoldStartedAt = nil
                    starterEffectSent = false
                    return [.cancelStarter]
                }
            }
        case .otherKeyDown, .otherMouseDown, .escape:
            if starterHoldStartedAt != nil && !starterRingOpen {
                starterHoldStartedAt = nil
                starterEffectSent = false
                return [.cancelStarter]
            }
            if starterRingOpen {
                starterRingOpen = false
                starterHoldStartedAt = nil
                starterEffectSent = false
                return input.isEscape ? [.cancelRing] : (input.isOtherKey ? [.cancelRing] : [])
            }
            if input.isEscape {
                if dragRingOpen { dragRingSuppressed = true }
                return [.cancelRing]
            }
        case let .tick(now):
            if dragActive && !dragRingOpen && !dragRingSuppressed && modifiers.isSuperset(of: dragKeys) {
                dragRingOpen = true
                return [.openDragRing(.zero)]
            }
            if let started = starterHoldStartedAt,
               !starterRingOpen,
               !starterEffectSent,
               now - started >= holdDelay,
               modifiers == starterKeys,
               !mouseIsDown,
               !dragActive {
                starterRingOpen = true
                starterEffectSent = true
                return [.openStarter]
            }
        }
        return []
    }
}

private extension RingGestureInput {
    var isEscape: Bool {
        if case .escape = self { return true }
        return false
    }

    var isOtherKey: Bool {
        if case .otherKeyDown = self { return true }
        return false
    }
}
