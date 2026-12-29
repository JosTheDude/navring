import CoreGraphics
import Foundation
import Testing
@testable import Navring

@Suite struct KeyboardTests {

    @MainActor @Test func cleanKeyboardItemIsAStarterRingToggle() {
        let item = KeyboardModule.items.first { $0.id == "system.cleanKeyboard" }
        #expect(item?.rings.contains(.starter) == true)
        #expect(item?.isOn != nil)
        #expect(item?.run != nil)
    }
    private func startedMachine(duration: TimeInterval = 30, lockPointer: Bool = true, at now: TimeInterval = 0, commands: CommandKeyState = .none) -> CleanKeyboardMachine {
        var machine = CleanKeyboardMachine()
        machine.start(
            configuration: CleanKeyboardConfiguration(duration: duration, lockPointer: lockPointer),
            at: now,
            initialCommands: commands
        )
        return machine
    }

    @Test func unlockedMachinePassesEverything() {
        var machine = CleanKeyboardMachine()
        #expect(machine.handle(.keyDown, at: 0) == .pass)
        #expect(machine.handle(.systemDefined, at: 0) == .pass)
        #expect(machine.handle(.pointer, at: 0) == .pass)
    }

    @Test func lockedMachineSwallowsKeysFlagsAndMediaKeys() {
        var machine = startedMachine()
        #expect(machine.handle(.keyDown, at: 1) == .swallow)
        #expect(machine.handle(.keyUp, at: 1) == .swallow)
        #expect(machine.handle(.flagsChanged, at: 1) == .swallow)
        #expect(machine.handle(.systemDefined, at: 1) == .swallow)
    }

    @Test func pointerLockIsOptional() {
        var lockedPointer = startedMachine(lockPointer: true)
        #expect(lockedPointer.handle(.pointer, at: 1) == .swallow)

        var passingPointer = startedMachine(lockPointer: false)
        #expect(passingPointer.handle(.pointer, at: 1) == .pass)
        #expect(passingPointer.handle(.keyDown, at: 1) == .swallow)
    }

    @Test func pointerComesBackBeforeTheKeys() {
        var machine = CleanKeyboardMachine()
        machine.start(configuration: CleanKeyboardConfiguration(duration: 300, lockPointer: true, pointerDuration: 30), at: 0)
        #expect(machine.handle(.pointer, at: 29.9) == .swallow)
        #expect(machine.handle(.pointer, at: 30) == .pass)
        #expect(machine.handle(.keyDown, at: 30) == .swallow)
    }

    @Test func holdingBothCommandKeysForOneSecondUnlocks() {
        var machine = startedMachine()
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: false), at: 0.1) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 0.2) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 1.199) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 1.2) == .unlock)
        #expect(!machine.isLocked)
        #expect(machine.handle(.keyDown, commands: .none, at: 1.3) == .pass)
    }

    @Test func commandHoldCanCompleteWithoutAnotherKeyEvent() {
        var machine = startedMachine()
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 0.2) == .swallow)
        let prematureHoldUnlock = machine.unlockIfCommandHoldComplete(at: 1.199)
        #expect(!prematureHoldUnlock)
        #expect(machine.isLocked)
        let completedHoldUnlock = machine.unlockIfCommandHoldComplete(at: 1.2)
        #expect(completedHoldUnlock)
        #expect(!machine.isLocked)
    }

    @Test func oneCommandKeyAloneNeverUnlocks() {
        var machine = startedMachine()
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: false), at: 0) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: false), at: 5) == .swallow)
        #expect(machine.isLocked)
    }

    @Test func commandsAlreadyHeldAtStartMustBeReleasedAndPressedAgain() {
        var machine = startedMachine(commands: CommandKeyState(left: true, right: true))
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 2) == .swallow)
        #expect(machine.isLocked)
        #expect(machine.handle(.flagsChanged, commands: .none, at: 2.1) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 2.2) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 3.199) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 3.2) == .unlock)
    }

    @Test func releasingOneCommandResetsTheHold() {
        var machine = startedMachine()
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 0.5) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: false), at: 1) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 1.5) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 2.499) == .swallow)
        #expect(machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 2.5) == .unlock)
    }

    @Test func lockExpiresAtChosenDuration() {
        var machine = startedMachine(duration: 30)
        #expect(machine.remaining(at: 0) == 30)
        #expect(machine.handle(.keyDown, at: 29.999) == .swallow)
        #expect(machine.handle(.keyDown, at: 30) == .unlock)
        #expect(!machine.isLocked)
    }

    @Test func explicitExpiryCheckWorksWithoutInput() {
        var machine = startedMachine(duration: 30)
        let prematureExpiry = machine.expireIfNeeded(at: 29.999)
        #expect(!prematureExpiry)
        let expired = machine.expireIfNeeded(at: 30)
        #expect(expired)
        #expect(!machine.isLocked)
    }

    @Test func durationIsHardCappedAtFifteenMinutes() {
        var machine = startedMachine(duration: 60 * 60)
        #expect(machine.remaining(at: 0) == CleanKeyboardConfiguration.hardLimit)
        #expect(machine.handle(.keyDown, at: CleanKeyboardConfiguration.hardLimit - 0.001) == .swallow)
        #expect(machine.handle(.keyDown, at: CleanKeyboardConfiguration.hardLimit) == .unlock)
    }

    @Test func nonInputEventsPassButDoNotUnlock() {
        var machine = startedMachine()
        #expect(machine.handle(.other, at: 1) == .pass)
        #expect(machine.isLocked)
    }

    @Test func eventMaskCoversKeyboardAndMediaKeys() {
        let mask = CleanKeyboardController.eventMask(lockPointer: false)
        #expect(mask & (CGEventMask(1) << CGEventType.keyDown.rawValue) != 0)
        #expect(mask & (CGEventMask(1) << CGEventType.keyUp.rawValue) != 0)
        #expect(mask & (CGEventMask(1) << CGEventType.flagsChanged.rawValue) != 0)
        #expect(mask & (CGEventMask(1) << CleanKeyboardTapEngine.systemDefinedRawValue) != 0)
        #expect(mask & (CGEventMask(1) << CGEventType.mouseMoved.rawValue) == 0)
    }

    @Test func eventMaskCoversMouseAndTrackpadOnlyWhenRequested() {
        let locked = CleanKeyboardController.eventMask(lockPointer: true)
        #expect(locked & (CGEventMask(1) << CGEventType.mouseMoved.rawValue) != 0)
        #expect(locked & (CGEventMask(1) << CGEventType.scrollWheel.rawValue) != 0)
        for raw in CleanKeyboardTapEngine.trackpadGestureRawValues {
            #expect(locked & (CGEventMask(1) << raw) != 0)
        }
    }

    @Test func inputKindsCoverMediaKeysAndTrackpadGestures() {
        if let systemDefined = CGEventType(rawValue: CleanKeyboardTapEngine.systemDefinedRawValue) {
            #expect(CleanKeyboardTapEngine.inputKind(for: systemDefined) == .systemDefined)
        }
        if let swipe = CGEventType(rawValue: 31) {
            #expect(CleanKeyboardTapEngine.inputKind(for: swipe) == .pointer)
        }
        #expect(CleanKeyboardTapEngine.inputKind(for: .keyDown) == .keyDown)
        #expect(CleanKeyboardTapEngine.inputKind(for: .scrollWheel) == .pointer)
    }
}

extension KeyboardTests {
    @Test func lettingGoAfterAFullSecondUnlocks() {
        var machine = CleanKeyboardMachine()
        machine.start(configuration: CleanKeyboardConfiguration(duration: 30, lockPointer: true), at: 0)
        _ = machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: true), at: 0.02)
        let tooEarly = machine.unlockIfCommandHoldComplete(at: 1.0)
        #expect(!tooEarly)
        let release = machine.handle(.flagsChanged, commands: CommandKeyState(left: true, right: false), at: 1.07)
        #expect(release == .unlock)
        #expect(!machine.isLocked)
    }
}
