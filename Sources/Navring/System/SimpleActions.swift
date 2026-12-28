import AppKit
import CoreAudio

@MainActor enum DarkModeAction {
    static func isOn() -> Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
    }

    static func toggle() {
        let lines = [
            "tell application \"System Events\"",
            "tell appearance preferences",
            "set dark mode to not dark mode",
            "end tell",
            "end tell",
        ]
        Jobs.run("Changing Dark Mode") { _ in
            let result = try await ProcessCommandRunner().run("/usr/bin/osascript", lines.flatMap { ["-e", $0] })
            guard result.status == 0 else {
                throw ToolError(SystemCommandError.message(result, fallback: "System Events refused the change."))
            }
            let dark = await MainActor.run { isOn() }
            return JobResult(message: dark ? "Dark Mode is on" : "Dark Mode is off")
        }
    }
}

@MainActor enum MissionControlAction {
    static func open() {
        let app = URL(fileURLWithPath: "/System/Applications/Mission Control.app", isDirectory: true)
        NSWorkspace.shared.open(app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Task { @MainActor in Jobs.fail(error.localizedDescription) } }
        }
    }
}

/// Public lock method: the documented Control-Command-Q Lock Screen shortcut, sent through System Events key code 12.
/// This is available on macOS 14 through 26 and needs the usual Automation/Accessibility permission for System Events.
@MainActor enum LockAction {
    static let lockScreenScript = "tell application \"System Events\" to key code 12 using {control down, command down}"

    static func lock() {
        Jobs.run("Locking screen") { _ in
            let result = try await ProcessCommandRunner().run("/usr/bin/osascript", ["-e", lockScreenScript])
            guard result.status == 0 else {
                throw ToolError(SystemCommandError.message(result, fallback: "System Events could not send the Lock Screen shortcut. Check Automation and Accessibility permissions."))
            }
            return JobResult(message: "Screen locked")
        }
    }
}

enum MuteController {
    static func isMuted() -> Bool {
        guard let device = defaultOutputDevice() else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &address) else { return false }
        var muted = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr && muted != 0
    }

    @discardableResult
    static func setMuted(_ muted: Bool) -> Bool {
        guard let device = defaultOutputDevice() else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &address) else { return false }
        var value = muted ? UInt32(1) : UInt32(0)
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    @MainActor static func toggle() {
        let newValue = !isMuted()
        if setMuted(newValue) {
            Jobs.note(newValue ? "Sound muted" : "Sound unmuted")
        } else {
            Jobs.fail("The output device does not support mute.")
        }
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }
}

@MainActor enum EmojiAction {
    static func openPalette(frontApp: NSRunningApplication?) {
        // The palette inserts into the active text target, so first hand focus back to the app that was in front.
        frontApp?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.orderFrontCharacterPalette(nil)
        }
    }
}

@MainActor final class SystemColorStore: ObservableObject {
    static let shared = SystemColorStore()

    @Published private(set) var recentHexes: [String]
    private let defaults: UserDefaults
    private let key = "system.color.recent"
    private var sampler: NSColorSampler?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.recentHexes = defaults.stringArray(forKey: key) ?? []
    }

    func pick() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            guard let color, let hex = HexColor.hex(from: color) else { return }
            Task { @MainActor in
                self?.record(hex)
                self?.copy(hex)
            }
        }
    }

    func record(_ hex: String) {
        guard let normalized = HexColor.normalized(hex) else { return }
        recentHexes.removeAll { $0.caseInsensitiveCompare(normalized) == .orderedSame }
        recentHexes.insert(normalized, at: 0)
        recentHexes = Array(recentHexes.prefix(8))
        defaults.set(recentHexes, forKey: key)
    }

    func copy(_ hex: String) {
        guard let normalized = HexColor.normalized(hex) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(normalized, forType: .string)
        Jobs.note("Colour copied", detail: normalized)
    }
}
