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
    /// One rule per account, so removing it on one never breaks the reset another account still needs.
    static let sudoersPath = "/etc/sudoers.d/navring-\(getuid())"
    static let installPrompt = "Navring needs permission to keep your Mac awake with the lid closed."
    static let removePrompt = "Navring needs permission to remove lid-closed awake mode."

    /// Named by numeric user id, so nothing needs quoting or validating.
    static func line(uid: uid_t) -> String {
        "#\(uid) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
    }

    /// Everything root runs is in this one string. A script or rule file on disk could be swapped by any process of
    /// this user while the password prompt is open. sudo ignores names with a dot, so the unchecked file is inert.
    static func installCommand(uid: uid_t) -> String {
        "set -eu; umask 077; t=$(/usr/bin/mktemp /etc/sudoers.d/.navring.XXXXXX); trap '/bin/rm -f $t' EXIT; "
            + "/bin/echo '\(line(uid: uid))' > $t; /usr/sbin/visudo -cf $t >/dev/null; "
            + "/usr/sbin/chown root:wheel $t; /bin/chmod 0440 $t; /bin/mv -f $t \(sudoersPath)"
    }

    static func installAppleScript(uid: uid_t) -> String { appleScript(installCommand(uid: uid), prompt: installPrompt) }
    static let removeAppleScript = appleScript("/bin/rm -f \(sudoersPath)", prompt: removePrompt)

    private static func appleScript(_ command: String, prompt: String) -> String {
        "do shell script \"\(command)\" with prompt \"\(prompt)\" with administrator privileges"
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
    /// Sleep could not be turned back on. Tried again until it works, and shown until then.
    @Published private(set) var sleepStillDisabled = false

    private let runner: any CommandRunning
    private let synchronousRunner: any SynchronousCommandRunning
    private let assertions: any PowerAsserting
    private let battery: @Sendable () -> BatteryStatus
    private let thermal: @Sendable () -> ProcessInfo.ThermalState
    private let defaults: UserDefaults
    private let supportFolder: URL
    private let now: @Sendable () -> Date
    private let notify: @MainActor (String, String?, _ isProblem: Bool) -> Void
    private var assertionID: IOPMAssertionID?
    private var timerTask: Task<Void, Never>?
    private var lidSleepIsActive = false
    private var enablingLidSleep = false
    private var quitting = false
    private var retryTask: Task<Void, Never>?
    private let retryDelay: Duration
    private var lastChange: Task<Void, Never>?
    private var powerCheckCount = 0

    init(runner: any CommandRunning = ProcessCommandRunner(),
         synchronousRunner: any SynchronousCommandRunning = ProcessCommandRunner(),
         assertions: any PowerAsserting = IOAsserting(),
         battery: @escaping @Sendable () -> BatteryStatus = { SystemBatteryProvider().status() },
         thermal: @escaping @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
         defaults: UserDefaults = .standard,
         supportFolder: URL? = nil,
         initiallyInstalled: Bool? = nil,
         retryDelay: Duration = .seconds(30),
         now: @escaping @Sendable () -> Date = { Date() },
         notify: @escaping @MainActor (String, String?, _ isProblem: Bool) -> Void = { title, detail, isProblem in
             if isProblem { Jobs.warn(title, detail: detail) } else { Jobs.note(title, detail: detail) }
         }) {
        self.runner = runner
        self.synchronousRunner = synchronousRunner
        self.assertions = assertions
        self.battery = battery
        self.thermal = thermal
        self.defaults = defaults
        self.supportFolder = supportFolder ?? Self.defaultSupportFolder()
        self.retryDelay = retryDelay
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
    var markerFile: URL { supportFolder.appendingPathComponent("lid-closed-active") }

    /// Runs one change at a time, so a slow "on" can never land after a later "off". The new task also keeps going when
    /// the caller is cancelled: ending a session cancels the timer that asked for it, and sleep must still be restored.
    private func serially(_ change: @escaping @MainActor () async -> Void) async {
        let previous = lastChange
        let task = Task { await previous?.value; await change() }
        lastChange = task
        await task.value
    }

    func select(_ duration: AwakeDuration) {
        Task {
            await serially {
                if self.activeDuration == duration {
                    if await self.stopNow() { self.notify("Keep Awake is off", nil, false) }
                } else {
                    await self.startNow(duration)
                    if self.activeDuration == duration { self.notify("Keep Awake is on", duration.title, false) }
                }
            }
        }
    }

    func start(_ duration: AwakeDuration) async { await serially { await self.startNow(duration) } }

    @discardableResult
    func stop() async -> Bool {
        var stopped = true
        await serially { stopped = await self.stopNow() }
        return stopped
    }

    /// Something to undo before the app may go: a session, a change still running, or a reset that failed.
    var needsStopBeforeQuit: Bool {
        isActive || lidSleepIsActive || enablingLidSleep || FileManager.default.fileExists(atPath: markerFile.path)
    }

    /// Joins the queue, so an "on" still running cannot land after the reset. Nothing new starts afterwards.
    /// False when an "on" is still running after `limit`. The queued reset then still runs, as long as the app stays.
    func stopBeforeQuit(within limit: Duration = .seconds(10)) async -> Bool {
        quitting = true
        var stopped = false
        Task { await stop(); stopped = true }
        let deadline = ContinuousClock.now + limit
        while !stopped, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
        guard stopped || !enablingLidSleep else {
            quitting = false
            return false
        }
        return true
    }

    private func startNow(_ duration: AwakeDuration) async {
        guard !quitting else { return }
        await stopNow()
        let currentBattery = battery()
        if currentBattery.isOnBattery && currentBattery.percent < 15 {
            statusDetail = "Keep Awake is unavailable because the battery is low."
            notify("Keep Awake is unavailable", "Battery is under 15%.", true)
            return
        }
        let heat = thermal()
        if heat == .serious || heat == .critical {
            statusDetail = "Keep Awake is unavailable because the Mac is hot."
            notify("Keep Awake is unavailable", "The Mac is hot.", true)
            return
        }
        guard let assertion = assertions.acquire(reason: "Navring Keep Awake") else {
            statusDetail = "macOS refused the power assertion."
            notify("Keep Awake could not start", "macOS refused the power assertion.", true)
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
                notify("Lid-closed mode could not start", error.localizedDescription, true)
                await stopNow()
                return
            }
        }
        startTimer()
    }

    /// False when sleep is still disabled.
    @discardableResult
    private func stopNow() async -> Bool {
        timerTask?.cancel()
        timerTask = nil
        if let assertionID {
            assertions.release(assertionID)
            self.assertionID = nil
        }
        if lidSleepIsActive || FileManager.default.fileExists(atPath: markerFile.path) {
            do { try await setDisableSleep(false) } catch { resetFailed(error) }
        }
        activeDuration = nil
        endsAt = nil
        return !sleepStillDisabled
    }

    private func resetFailed(_ error: Error) {
        statusDetail = "Sleep is still turned off, and Navring keeps trying to turn it back on: \(error.localizedDescription)"
        if !sleepStillDisabled { notify("Your Mac may stay awake with the lid closed", error.localizedDescription, true) }
        sleepStillDisabled = true
        guard retryTask == nil else { return }
        retryTask = Task { [weak self, retryDelay] in
            while !Task.isCancelled {
                try? await Task.sleep(for: retryDelay)
                guard let self, self.sleepStillDisabled else { break }
                await self.serially {
                    // A new lid-closed session wants sleep off. Its own end resets it.
                    guard self.sleepStillDisabled, !(self.isActive && self.lidClosedEnabled) else { return }
                    guard (try? await self.setDisableSleep(false)) != nil else { return }
                    self.statusDetail = nil
                    self.notify("Your Mac can sleep again", nil, false)
                }
            }
            self?.retryTask = nil
        }
    }

    /// The last chance, when `stopBeforeQuit` did not finish. applicationWillTerminate cannot await.
    func stopForQuit() {
        timerTask?.cancel()
        if let assertionID { assertions.release(assertionID) }
        assertionID = nil
        guard lidSleepIsActive || FileManager.default.fileExists(atPath: markerFile.path) else { return }
        // An "on" command already running would undo the reset. Let it finish first, and keep the marker so the next
        // launch resets once more.
        let wasEnabling = enablingLidSleep
        if wasEnabling { Thread.sleep(forTimeInterval: 1) }
        do {
            let result = try runBeforeExit("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
            guard result.status == 0 else { throw ToolError(SystemCommandError.message(result, fallback: "sudo refused the pmset command.")) }
            lidSleepIsActive = false
            if !wasEnabling { try? FileManager.default.removeItem(at: markerFile) }
        } catch {
            statusDetail = "Lid-closed sleep may still be disabled."
        }
    }

    /// A command that hangs must not keep the app from quitting. The marker then stays for the next launch.
    private func runBeforeExit(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        final class Box: @unchecked Sendable { var result: Result<CommandResult, Error>? }
        let box = Box(), done = DispatchSemaphore(value: 0), runner = synchronousRunner
        DispatchQueue.global(qos: .userInitiated).async {
            box.result = Result { try runner.runSynchronously(executable, arguments) }
            done.signal()
        }
        guard done.wait(timeout: .now() + 3) == .success, let result = box.result else {
            throw ToolError("The command took too long.")
        }
        return try result.get()
    }

    func recoverAfterCrash() {
        guard FileManager.default.fileExists(atPath: markerFile.path) else { return }
        Task { await recoverAfterCrashNow() }
    }

    func recoverAfterCrashNow() async { await serially { await self.recover() } }

    private func recover() async {
        guard FileManager.default.fileExists(atPath: markerFile.path) else { return }
        do {
            try await setDisableSleep(false)
            statusDetail = "Lid-closed mode was reset after an unexpected quit."
        } catch { resetFailed(error) }
    }

    private var hasExpired: Bool { endsAt.map { now() >= $0 } ?? false }

    func tick() async {
        guard activeDuration != nil else { return }
        if hasExpired {
            await serially {
                // A new session may have started while this waited its turn.
                guard self.hasExpired else { return }
                if await self.stopNow() { self.notify("Keep Awake ended", nil, false) }
            }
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
            guard await stop() else { return }
            statusDetail = "Keep Awake stopped because the battery is low."
            notify("Keep Awake stopped", "Battery is under 15%.", true)
            return
        }
        let heat = thermal()
        if heat == .serious || heat == .critical {
            guard await stop() else { return }
            statusDetail = "Keep Awake stopped because the Mac is hot."
            notify("Keep Awake stopped", "The Mac is hot.", true)
        }
    }

    func toggleLidClosed() {
        Task {
            let turnOn = !lidClosedEnabled
            if turnOn, lidModeInstallation != .installed { await installLidMode() }
            if !turnOn || lidModeInstallation == .installed {
                if !sleepStillDisabled { statusDetail = nil }
                await setLidClosed(turnOn)
            }
            if turnOn, let statusDetail {
                notify("Lid-closed mode could not start", statusDetail, true)
            } else if !sleepStillDisabled, lidClosedEnabled == turnOn { // a failed reset has its own card
                notify(turnOn ? "Lid-closed mode is on" : "Lid-closed mode is off",
                       turnOn && !isActive ? "It works while Keep Awake is on." : nil, false)
            }
        }
    }

    func setLidClosed(_ enabled: Bool) async {
        lidClosedEnabled = enabled
        defaults.set(enabled, forKey: "system.awake.lidClosed")
        await serially {
            guard self.activeDuration != nil, self.lidClosedEnabled == enabled else { return }
            do { try await self.setDisableSleep(enabled) }
            catch {
                if enabled { self.statusDetail = "Lid-closed mode failed: \(error.localizedDescription)" } else { self.resetFailed(error) }
            }
        }
    }

    func installLidMode() async {
        guard !lidModeInstallation.isBusy else { return }
        lidModeInstallation = .installing
        statusDetail = nil
        do {
            let install = try await runner.run("/usr/bin/osascript", ["-e", AwakeSudoers.installAppleScript(uid: getuid())])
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
        // While the rule still exists: turning the mode off needs it
        if lidClosedEnabled { await setLidClosed(false) }
        // Only the reset waits its turn. The password prompt must not hold up a stop for low battery or heat.
        var resetError: Error?
        await serially {
            guard self.lidSleepIsActive || FileManager.default.fileExists(atPath: self.markerFile.path) else { return }
            do { try await self.setDisableSleep(false) } catch { resetError = error }
        }
        do {
            if let resetError { throw resetError }
            let remove = try await runner.run("/usr/bin/osascript", ["-e", AwakeSudoers.removeAppleScript])
            guard remove.status == 0 else {
                throw ToolError(SystemCommandError.message(remove, fallback: "The administrator removal did not finish."))
            }
            lidModeInstallation = .notInstalled
        } catch {
            lidModeInstallation = .installed // still there, so Remove can be tried again
            statusDetail = error.localizedDescription
        }
    }

    private func writeSecure(_ data: Data, to url: URL, permissions: Int) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    private func setDisableSleep(_ enabled: Bool) async throws {
        let value = enabled ? "1" : "0"
        let hadMarker = FileManager.default.fileExists(atPath: markerFile.path)
        enablingLidSleep = enabled
        defer { enablingLidSleep = false }
        if enabled {
            try FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try writeSecure(Data("lid-closed awake active\n".utf8), to: markerFile, permissions: 0o600)
        }
        let result = try await runner.run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", value])
        guard result.status == 0 else {
            if enabled && !hadMarker { try? FileManager.default.removeItem(at: markerFile) }
            throw ToolError(SystemCommandError.message(result, fallback: "sudo refused the pmset command."))
        }
        lidSleepIsActive = enabled
        sleepStillDisabled = false
        if !enabled { try? FileManager.default.removeItem(at: markerFile) }
    }

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(200))
            }
        }
    }

    func timeRemaining(at date: Date = Date()) -> TimeInterval? {
        guard activeDuration != nil else { return nil }
        guard let endsAt else { return nil }
        return max(0, endsAt.timeIntervalSince(date))
    }
}
