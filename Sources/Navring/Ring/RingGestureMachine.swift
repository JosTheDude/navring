import Foundation

struct ModifierState: Equatable {
    var option = false
    var command = false
    var shift = false
    var control = false
    var function = false
    var capsLock = false

    var isExactlyOptionCommand: Bool {
        option && command && !shift && !control && !function
    }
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

    private var mouseIsDown = false
    private var dragActive = false
    private var dragRingOpen = false
    private var dragRingSuppressed = false
    private var starterHoldStartedAt: TimeInterval?
    private var starterRingOpen = false
    private var starterEffectSent = false
    private var modifiers = ModifierState()

    init(holdDelay: TimeInterval = 0.55) {
        self.holdDelay = holdDelay
    }

    var isHoldingStarter: Bool {
        starterHoldStartedAt != nil && !starterRingOpen
    }

    mutating func ringClosed() {
        dragRingOpen = false
        // Option is often still held when a drag ring closes. Wait for a fresh press before opening another.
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
            if dragActive && !dragRingOpen && !dragRingSuppressed && modifiers.option {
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
            if !next.option { dragRingSuppressed = false }
            if dragActive && !dragRingOpen && !dragRingSuppressed && next.option {
                dragRingOpen = true
                return [.openDragRing(.zero)]
            }
            if next.isExactlyOptionCommand {
                // Only a fresh press counts. Polling repeats the same state, which must neither restart a cancelled
                // hold nor finish an open ring.
                if !previous.isExactlyOptionCommand && !mouseIsDown && !dragActive && !starterRingOpen {
                    starterHoldStartedAt = at
                }
            } else if previous.isExactlyOptionCommand || starterHoldStartedAt != nil {
                if starterRingOpen {
                    starterRingOpen = false
                    starterHoldStartedAt = nil
                    starterEffectSent = false
                    // One of the two may already be up again: polling only sees the end result.
                    let extraModifier = next.shift || next.control || next.function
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
            if dragActive && !dragRingOpen && !dragRingSuppressed && modifiers.option {
                dragRingOpen = true
                return [.openDragRing(.zero)]
            }
            if let started = starterHoldStartedAt,
               !starterRingOpen,
               !starterEffectSent,
               now - started >= holdDelay,
               modifiers.isExactlyOptionCommand,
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
