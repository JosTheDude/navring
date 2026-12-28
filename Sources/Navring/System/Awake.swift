import AppKit
import Combine
import IOKit.ps
import IOKit.pwr_mgt

enum AwakeDuration: String, CaseIterable, Codable {
    case oneHour, threeHours, eightHours, indefinite

    var title: String {
        switch self {
        case .oneHour: "1 hour"
        case .threeHours: "3 hours"
        case .eightHours: "8 hours"
        case .indefinite: "Until turned off"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .oneHour: 3600
        case .threeHours: 3 * 3600
        case .eightHours: 8 * 3600
        case .indefinite: nil
        }
    }
}

struct BatteryStatus: Equatable {
    var isOnBattery: Bool
    var percent: Int
}

enum LidModeInstallation: Equatable {
    case notInstalled, installed, installing, removing, failed(String)

    var isInstalled: Bool { self == .installed }
    var isBusy: Bool { self == .installing || self == .removing }
}

protocol PowerAsserting: Sendable {
    func acquire(reason: String) -> IOPMAssertionID?
    func release(_ assertion: IOPMAssertionID)
}

struct IOAsserting: PowerAsserting {
    func acquire(reason: String) -> IOPMAssertionID? {
        var assertion = IOPMAssertionID(0)
        // CFSTR constants are not imported into Swift. This is kIOPMAssertionTypePreventUserIdleSystemSleep.
        let type = "PreventUserIdleSystemSleep" as CFString
        let result = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &assertion)
        return result == kIOReturnSuccess ? assertion : nil
    }

    func release(_ assertion: IOPMAssertionID) {
        IOPMAssertionRelease(assertion)
    }
}

struct SystemBatteryProvider: Sendable {
    func status() -> BatteryStatus {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sourceList = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryStatus(isOnBattery: false, percent: 100)
        }
        for source in sourceList {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == "InternalBattery" else { continue }
            let current = (description[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue ?? 0
            let maximum = max((description[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue ?? 100, 1)
            let percent = Int((current / maximum * 100).rounded())
            return BatteryStatus(isOnBattery: description[kIOPSPowerSourceStateKey] as? String == "Battery Power", percent: percent)
        }
        return BatteryStatus(isOnBattery: false, percent: 100)
    }
}

enum AwakeSudoers {
    static let sudoersPath = "/etc/sudoers.d/navring"
    static let installPrompt = "Navring needs permission to keep your Mac awake with the lid closed."
    static let removePrompt = "Navring needs permission to remove lid-closed awake mode."

    // The administrator commands deliberately contain no user or path interpolation. HOME is expanded by the shell.
    static let installAppleScript = #"do shell script "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=\"$HOME\" /bin/sh \"$HOME/Library/Application Support/Navring/awake-sudoers/install.sh\"" with administrator privileges with prompt "Navring needs permission to keep your Mac awake with the lid closed.""#
    static let removeAppleScript = #"do shell script "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME=\"$HOME\" /bin/sh \"$HOME/Library/Application Support/Navring/awake-sudoers/uninstall.sh\"" with administrator privileges with prompt "Navring needs permission to remove lid-closed awake mode.""#

    static let installScript = #"""
    #!/bin/sh
    set -eu
    DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
    /usr/sbin/visudo -cf "$DIR/navring" >/dev/null
    /usr/bin/install -o root -g wheel -m 0440 "$DIR/navring" /etc/sudoers.d/navring
    """# + "\n"

    static let uninstallScript = #"""
    #!/bin/sh
    set -eu
    /bin/rm -f /etc/sudoers.d/navring
    """# + "\n"

    static func validUserName(_ name: String) -> String? {
        guard name.count <= 32, let first = name.first, first.isASCII else { return nil }
        guard (first >= "a" && first <= "z") || (first >= "A" && first <= "Z") || first == "_" else { return nil }
        guard name.allSatisfy({ character in
            (character >= "a" && character <= "z") || (character >= "A" && character <= "Z") || (character >= "0" && character <= "9") || character == "_" || character == "-"
        }) else { return nil }
        return name
    }

    static func line(forUserName userName: String) -> String {
        "\(userName) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n"
    }
}

/// Keeps the Mac awake, including the carefully separated sudoers state machine for lid-closed operation.
@MainActor final class AwakeController: ObservableObject {
    static let shared = AwakeController()

    @Published private(set) var activeDuration: AwakeDuration?
    @Published private(set) var endsAt: Date?
    @Published private(set) var lidClosedEnabled: Bool
    @Published private(set) var lidModeInstallation: LidModeInstallation
    @Published private(set) var statusDetail: String?

    private let runner: any CommandRunning
    private let synchronousRunner: any SynchronousCommandRunning
    private let assertions: any PowerAsserting
    private let battery: @Sendable () -> BatteryStatus
    private let thermal: @Sendable () -> ProcessInfo.ThermalState
    private let defaults: UserDefaults
    private let supportFolder: URL
    private let now: @Sendable () -> Date
    private let notify: @MainActor (String, String?) -> Void
    private var assertionID: IOPMAssertionID?
    private var timerTask: Task<Void, Never>?
    private var lidSleepIsActive = false
    private var powerCheckCount = 0

    init(runner: any CommandRunning = ProcessCommandRunner(),
         synchronousRunner: any SynchronousCommandRunning = ProcessCommandRunner(),
         assertions: any PowerAsserting = IOAsserting(),
         battery: @escaping @Sendable () -> BatteryStatus = { SystemBatteryProvider().status() },
         thermal: @escaping @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
         defaults: UserDefaults = .standard,
         supportFolder: URL? = nil,
         initiallyInstalled: Bool? = nil,
         now: @escaping @Sendable () -> Date = { Date() },
         notify: @escaping @MainActor (String, String?) -> Void = { title, detail in Jobs.note(title, detail: detail) }) {
        self.runner = runner
        self.synchronousRunner = synchronousRunner
        self.assertions = assertions
        self.battery = battery
        self.thermal = thermal
        self.defaults = defaults
        self.supportFolder = supportFolder ?? Self.defaultSupportFolder()
        self.now = now
        self.notify = notify
        self.lidClosedEnabled = defaults.bool(forKey: "system.awake.lidClosed")
        let installed = initiallyInstalled ?? FileManager.default.fileExists(atPath: AwakeSudoers.sudoersPath)
        self.lidModeInstallation = installed ? .installed : .notInstalled
    }

    static func defaultSupportFolder() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Navring", isDirectory: true)
    }

    var isActive: Bool { activeDuration != nil }
    var installationFolder: URL { supportFolder.appendingPathComponent("awake-sudoers", isDirectory: true) }
    var markerFile: URL { supportFolder.appendingPathComponent("lid-closed-active") }

    func select(_ duration: AwakeDuration) {
        Task {
            if activeDuration == duration { await stop() } else { await start(duration) }
        }
    }

    func start(_ duration: AwakeDuration) async {
        await stop()
        let currentBattery = battery()
        if currentBattery.isOnBattery && currentBattery.percent < 15 {
            statusDetail = "Keep Awake is unavailable because the battery is low."
            notify("Keep Awake is unavailable", "Battery is under 15%.")
            return
        }
        let heat = thermal()
        if heat == .serious || heat == .critical {
            statusDetail = "Keep Awake is unavailable because the Mac is hot."
            notify("Keep Awake is unavailable", "The Mac is hot.")
            return
        }
        guard let assertion = assertions.acquire(reason: "Navring Keep Awake") else {
            statusDetail = "macOS refused the power assertion."
            notify("Keep Awake could not start", "macOS refused the power assertion.")
            return
        }
        assertionID = assertion
        activeDuration = duration
        endsAt = duration.seconds.map { now().addingTimeInterval($0) }
        statusDetail = nil
        if lidClosedEnabled {
            do { try await setDisableSleep(true) }
            catch {
                statusDetail = "Lid-closed mode could not start: \(error.localizedDescription)"
                notify("Lid-closed mode could not start", error.localizedDescription)
                await stop()
                return
            }
        }
        startTimer()
    }

    func stop() async {
        timerTask?.cancel()
        timerTask = nil
        if let assertionID {
            assertions.release(assertionID)
            self.assertionID = nil
        }
        if lidSleepIsActive || FileManager.default.fileExists(atPath: markerFile.path) {
            do {
                try await setDisableSleep(false)
                lidSleepIsActive = false
            } catch {
                statusDetail = "Lid-closed sleep is still disabled: \(error.localizedDescription)"
            }
        }
        activeDuration = nil
        endsAt = nil
    }

    /// applicationWillTerminate cannot await. Resetting through sudo is one short process and is best-effort at quit.
    func stopForQuit() {
        timerTask?.cancel()
        if let assertionID { assertions.release(assertionID) }
        assertionID = nil
        guard lidSleepIsActive || FileManager.default.fileExists(atPath: markerFile.path) else { return }
        do {
            _ = try synchronousRunner.runSynchronously("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
            lidSleepIsActive = false
            try? FileManager.default.removeItem(at: markerFile)
        } catch {
            statusDetail = "Lid-closed sleep may still be disabled."
        }
    }

    func recoverAfterCrash() {
        guard FileManager.default.fileExists(atPath: markerFile.path) else { return }
        Task { await recoverAfterCrashNow() }
    }

    func recoverAfterCrashNow() async {
        guard FileManager.default.fileExists(atPath: markerFile.path) else { return }
        do {
            try await setDisableSleep(false)
            lidSleepIsActive = false
            statusDetail = "Lid-closed mode was reset after an unexpected quit."
        } catch {
            statusDetail = "Lid-closed mode may still be on: \(error.localizedDescription)"
        }
    }

    func tick() async {
        guard activeDuration != nil else { return }
        if let endsAt, now() >= endsAt {
            await stop()
            notify("Keep Awake ended", nil)
            return
        }
        powerCheckCount += 1
        if powerCheckCount >= 15 {
            powerCheckCount = 0
            await powerCheckNow()
        }
    }

    func powerCheckNow() async {
        guard activeDuration != nil else { return }
        let battery = battery()
        if battery.isOnBattery && battery.percent < 15 {
            await stop()
            statusDetail = "Keep Awake stopped because the battery is low."
            notify("Keep Awake stopped", "Battery is under 15%.")
            return
        }
        let heat = thermal()
        if heat == .serious || heat == .critical {
            await stop()
            statusDetail = "Keep Awake stopped because the Mac is hot."
            notify("Keep Awake stopped", "The Mac is hot.")
        }
    }

    func toggleLidClosed() {
        Task {
            if lidClosedEnabled {
                await setLidClosed(false)
            } else {
                if lidModeInstallation != .installed { await installLidMode() }
                if lidModeInstallation == .installed { await setLidClosed(true) }
            }
        }
    }

    func setLidClosed(_ enabled: Bool) async {
        lidClosedEnabled = enabled
        defaults.set(enabled, forKey: "system.awake.lidClosed")
        guard activeDuration != nil else { return }
        do {
            try await setDisableSleep(enabled)
        } catch {
            statusDetail = "Lid-closed mode failed: \(error.localizedDescription)"
        }
    }

    func installLidMode() async {
        guard !lidModeInstallation.isBusy else { return }
        lidModeInstallation = .installing
        statusDetail = nil
        do {
            guard let user = AwakeSudoers.validUserName(NSUserName()) else {
                throw ToolError("This user name cannot be written safely to sudoers.")
            }
            let temporaryCandidate = FileManager.default.temporaryDirectory
                .appendingPathComponent("navring-sudoers-\(UUID().uuidString)")
            try writeSecure(Data(AwakeSudoers.line(forUserName: user).utf8), to: temporaryCandidate, permissions: 0o600)
            defer { try? FileManager.default.removeItem(at: temporaryCandidate) }
            let check = try await runner.run("/usr/sbin/visudo", ["-cf", temporaryCandidate.path])
            guard check.status == 0 else {
                throw ToolError(SystemCommandError.message(check, fallback: "visudo rejected the sudoers rule."))
            }
            try writeInstallFiles(userName: user)
            let install = try await runner.run("/usr/bin/osascript", ["-e", AwakeSudoers.installAppleScript])
            guard install.status == 0 else {
                throw ToolError(SystemCommandError.message(install, fallback: "The administrator install did not finish."))
            }
            lidModeInstallation = .installed
        } catch {
            lidModeInstallation = .failed(error.localizedDescription)
            statusDetail = error.localizedDescription
        }
    }

    func removeLidMode() async {
        guard !lidModeInstallation.isBusy else { return }
        lidModeInstallation = .removing
        do {
            if lidSleepIsActive || FileManager.default.fileExists(atPath: markerFile.path) {
                try await setDisableSleep(false)
                lidSleepIsActive = false
            }
            let remove = try await runner.run("/usr/bin/osascript", ["-e", AwakeSudoers.removeAppleScript])
            guard remove.status == 0 else {
                throw ToolError(SystemCommandError.message(remove, fallback: "The administrator removal did not finish."))
            }
            lidModeInstallation = .notInstalled
            if lidClosedEnabled { await setLidClosed(false) }
        } catch {
            lidModeInstallation = .failed(error.localizedDescription)
            statusDetail = error.localizedDescription
        }
    }

    private func writeInstallFiles(userName: String) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: installationFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: installationFolder.path)
        try writeSecure(Data(AwakeSudoers.line(forUserName: userName).utf8), to: installationFolder.appendingPathComponent("navring"), permissions: 0o600)
        try writeSecure(Data(AwakeSudoers.installScript.utf8), to: installationFolder.appendingPathComponent("install.sh"), permissions: 0o700)
        try writeSecure(Data(AwakeSudoers.uninstallScript.utf8), to: installationFolder.appendingPathComponent("uninstall.sh"), permissions: 0o700)
    }

    private func writeSecure(_ data: Data, to url: URL, permissions: Int) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    private func setDisableSleep(_ enabled: Bool) async throws {
        let value = enabled ? "1" : "0"
        if enabled {
            try FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try writeSecure(Data("lid-closed awake active\n".utf8), to: markerFile, permissions: 0o600)
        }
        let result = try await runner.run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", value])
        guard result.status == 0 else {
            if enabled { try? FileManager.default.removeItem(at: markerFile) }
            throw ToolError(SystemCommandError.message(result, fallback: "sudo refused the pmset command."))
        }
        lidSleepIsActive = enabled
        if !enabled { try? FileManager.default.removeItem(at: markerFile) }
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func timeRemaining(at date: Date = Date()) -> TimeInterval? {
        guard activeDuration != nil else { return nil }
        guard let endsAt else { return nil }
        return max(0, endsAt.timeIntervalSince(date))
    }
}
