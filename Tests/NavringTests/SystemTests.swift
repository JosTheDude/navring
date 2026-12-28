import AppKit
import Foundation
import Testing
@testable import Navring

private actor RecordingCommandRunner: CommandRunning {
    struct Call: Equatable {
        var executable: String
        var arguments: [String]
    }

    private var resultQueue: [CommandResult]
    private var recorded: [Call] = []

    init(results: [CommandResult] = []) {
        resultQueue = results
    }

    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        recorded.append(Call(executable: executable, arguments: arguments))
        if resultQueue.isEmpty {
            return CommandResult(status: 0, stdout: "", stderr: "")
        }
        return resultQueue.removeFirst()
    }

    func calls() -> [Call] { recorded }
}


private final class RecordingSynchronousRunner: SynchronousCommandRunning, @unchecked Sendable {
    private(set) var executable: String?
    private(set) var arguments: [String] = []

    func runSynchronously(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        self.executable = executable
        self.arguments = arguments
        return CommandResult(status: 0, stdout: "", stderr: "")
    }
}

private actor CreatingScreenshotRunner: CommandRunning {
    private let pngData: Data
    private var recordedExecutable: String?
    private var recordedArguments: [String] = []

    init(pngData: Data) { self.pngData = pngData }

    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        recordedExecutable = executable
        recordedArguments = arguments
        if let path = arguments.last {
            try pngData.write(to: URL(fileURLWithPath: path))
        }
        return CommandResult(status: 0, stdout: "", stderr: "")
    }

    func invocation() -> (String?, [String]) { (recordedExecutable, recordedArguments) }
}

private final class FakePowerAssertions: PowerAsserting, @unchecked Sendable {
    private let lock = NSLock()
    private var nextID = IOPMAssertionID(100)
    private(set) var acquireCount = 0
    private(set) var releaseCount = 0

    func acquire(reason: String) -> IOPMAssertionID? {
        lock.lock()
        defer { lock.unlock() }
        acquireCount += 1
        nextID += 1
        return nextID
    }

    func release(_ assertion: IOPMAssertionID) {
        lock.lock()
        defer { lock.unlock() }
        releaseCount += 1
    }

    func counts() -> (Int, Int) {
        lock.lock()
        defer { lock.unlock() }
        return (acquireCount, releaseCount)
    }
}

private final class DateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Date

    init(_ date: Date) { stored = date }

    var value: Date {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func advance(_ interval: TimeInterval) {
        lock.lock()
        stored = stored.addingTimeInterval(interval)
        lock.unlock()
    }
}

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("navring-system-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func uniquePasteboard() -> NSPasteboard {
    NSPasteboard(name: NSPasteboard.Name("navring-test-\(UUID().uuidString)"))
}

private func testPNGData() throws -> Data {
    try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
}

@MainActor private func successfulController(
    runner: RecordingCommandRunner,
    assertions: FakePowerAssertions,
    synchronousRunner: any SynchronousCommandRunning = ProcessCommandRunner(),
    folder: URL,
    installed: Bool = true,
    lidEnabled: Bool = false,
    battery: BatteryStatus = BatteryStatus(isOnBattery: false, percent: 100),
    thermal: ProcessInfo.ThermalState = .nominal,
    now: DateBox? = nil
) -> AwakeController {
    let suiteName = "navring-awake-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
    let box = now ?? DateBox(Date())
    if lidEnabled {
        defaults.set(true, forKey: "system.awake.lidClosed")
    }
    return AwakeController(
        runner: runner,
        synchronousRunner: synchronousRunner,
        assertions: assertions,
        battery: { battery },
        thermal: { thermal },
        defaults: defaults,
        supportFolder: folder,
        initiallyInstalled: installed,
        now: { box.value },
        notify: { _, _ in }
    )
}

@Suite struct SystemTests {
    @MainActor @Test func clipboardCapturesTextAndPersistsSecurely() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { "com.example.editor" })

        pasteboard.clearContents()
        pasteboard.setString("hello clipboard", forType: .string)
        #expect(store.captureNow(at: Date()))
        #expect(store.entries.count == 1)
        #expect(store.entries.first?.kind == .text)
        #expect(store.entries.first?.text == "hello clipboard")
        #expect(store.entries.first?.sourceBundleID == "com.example.editor")

        let folderMode = try #require(FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber).intValue & 0o777
        let entriesMode = try #require(FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("entries.json").path)[.posixPermissions] as? NSNumber).intValue & 0o777
        #expect(folderMode == 0o700)
        #expect(entriesMode == 0o600)

        let reloaded = ClipboardStore(folder: folder, pasteboard: uniquePasteboard())
        #expect(reloaded.entries.count == 1)
        #expect(reloaded.entries.first?.text == "hello clipboard")
    }

    @MainActor @Test func clipboardSkipsSecretPasteboardTypesAndExcludedApps() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for type in [ClipboardStore.concealedType, ClipboardStore.transientType, ClipboardStore.generatedType] {
            let pasteboard = uniquePasteboard()
            let store = ClipboardStore(folder: folder, pasteboard: pasteboard)
            pasteboard.clearContents()
            pasteboard.declareTypes([type, .string], owner: nil)
            pasteboard.setString("secret", forType: .string)
            #expect(!store.captureNow())
            #expect(store.entries.isEmpty)
        }

        let pasteboard = uniquePasteboard()
        let excluded = ClipboardStore(folder: folder, pasteboard: pasteboard, excludedBundleIDs: ["com.example.passwords"], sourceBundleID: { "com.example.passwords" })
        pasteboard.clearContents()
        pasteboard.setString("password", forType: .string)
        #expect(!excluded.captureNow())
        #expect(excluded.entries.isEmpty)
    }

    @MainActor @Test func clipboardDeduplicatesAndNeverDropsStarredEntries() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        var limits = ClipboardLimits()
        limits.maxEntries = 2
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, limits: limits)
        let base = Date()

        pasteboard.clearContents()
        pasteboard.setString("starred", forType: .string)
        #expect(store.captureNow(at: base))
        guard let starred = store.entries.first(where: { $0.text == "starred" }) else {
            Issue.record("starred fixture missing")
            return
        }
        store.setStarred(true, for: starred.id)

        for (offset, text) in [(1.0, "middle"), (2.0, "newest")] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            #expect(store.captureNow(at: base.addingTimeInterval(offset)))
        }

        pasteboard.clearContents()
        pasteboard.setString("middle", forType: .string)
        #expect(store.captureNow(at: base.addingTimeInterval(3)))
        // Starred entries are exempt from the count cap; two unstarred entries still fit.
        #expect(store.entries.count == 3)
        #expect(store.entries.contains { $0.text == "starred" && $0.starred })
        #expect(store.entries.contains { $0.text == "middle" })

        pasteboard.clearContents()
        pasteboard.setString("extra", forType: .string)
        #expect(store.captureNow(at: base.addingTimeInterval(4)))
        #expect(store.entries.count == 3)
        #expect(store.entries.contains { $0.text == "starred" && $0.starred })
        #expect(store.entries.contains { $0.text == "extra" })
        #expect(store.entries.contains { $0.text == "middle" })
        #expect(!store.entries.contains { $0.text == "newest" })
    }

    @MainActor @Test func clipboardAgesOutUnstarredOnly() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        var limits = ClipboardLimits()
        limits.maxAge = 100
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, limits: limits)
        let now = Date()

        pasteboard.clearContents()
        pasteboard.setString("old", forType: .string)
        #expect(store.captureNow(at: now.addingTimeInterval(-200)))
        pasteboard.clearContents()
        pasteboard.setString("new", forType: .string)
        #expect(store.captureNow(at: now))
        #expect(store.entries.count == 1)
        #expect(store.entries.first?.text == "new")

        pasteboard.clearContents()
        pasteboard.setString("old starred", forType: .string)
        #expect(store.captureNow(at: now.addingTimeInterval(-50)))
        if let entry = store.entries.first(where: { $0.text == "old starred" }) {
            store.setStarred(true, for: entry.id)
        }
        pasteboard.clearContents()
        pasteboard.setString("another", forType: .string)
        #expect(store.captureNow(at: now.addingTimeInterval(101)))
        #expect(store.entries.contains { $0.text == "old starred" })
    }

    @MainActor @Test func clipboardCapturesImagesFilesColoursAndWritesThemBack() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard)

        let png = try testPNGData()
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        #expect(store.captureNow())
        guard let image = store.entries.first(where: { $0.kind == .image }) else {
            Issue.record("image entry missing")
            return
        }
        #expect(store.imageURL(for: image) != nil)
        #expect(store.writeToPasteboard(image))
        #expect(pasteboard.data(forType: .png) == png)

        let file = folder.appendingPathComponent("example.txt")
        try "file".write(to: file, atomically: true, encoding: .utf8)
        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([NSURL(fileURLWithPath: file.path)]))
        #expect(store.captureNow())
        #expect(store.entries.first?.kind == .file)
        #expect(store.entries.first?.filePaths == [file.path])
        if let fileEntry = store.entries.first {
            #expect(store.writeToPasteboard(fileEntry))
            let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL]
            #expect(urls?.first?.path == file.path)
        }

        try FileManager.default.removeItem(at: file)
        pasteboard.clearContents()
        pasteboard.setString("keep", forType: .string)
        if let missingFileEntry = store.entries.first(where: { $0.kind == .file }) {
            #expect(!store.writeToPasteboard(missingFileEntry))
            #expect(pasteboard.string(forType: .string) == "keep")
        }

        pasteboard.clearContents()
        #expect(pasteboard.writeObjects([NSColor(srgbRed: 74.0 / 255, green: 144.0 / 255, blue: 217.0 / 255, alpha: 1)]))
        #expect(store.captureNow())
        #expect(store.entries.first?.kind == .color)
        #expect(store.entries.first?.text == "#4A90D9")
        if let colour = store.entries.first {
            #expect(store.writeToPasteboard(colour))
            #expect((pasteboard.readObjects(forClasses: [NSColor.self], options: nil)?.first as? NSColor) != nil)
        }

        pasteboard.clearContents()
        let link = try #require(NSURL(string: "https://example.com/releases"))
        #expect(pasteboard.writeObjects([link]))
        #expect(store.captureNow())
        #expect(store.entries.first?.kind == .link)
        #expect(store.entries.first?.text == "https://example.com/releases")
    }

    @MainActor @Test func clipboardUsesDeclaredSourceAndDeletesEntries() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { "com.example.frontmost" })
        pasteboard.clearContents()
        pasteboard.declareTypes([ClipboardStore.sourceType, .string], owner: nil)
        pasteboard.setString("com.example.declared", forType: ClipboardStore.sourceType)
        pasteboard.setString("declared text", forType: .string)
        #expect(store.captureNow())
        #expect(store.entries.first?.sourceBundleID == "com.example.declared")

        if let id = store.entries.first?.id {
            store.delete(id)
            #expect(store.entries.isEmpty)
        }
    }

    @MainActor @Test func clipboardImageByteCapKeepsStarredImages() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let png = try testPNGData()
        var limits = ClipboardLimits()
        limits.maxEntries = 10
        limits.maxImageBytes = png.count * 2 + 1
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, limits: limits)

        func captureImage(_ data: Data, _ offset: TimeInterval) {
            pasteboard.clearContents()
            pasteboard.setData(data, forType: .png)
            #expect(store.captureNow(at: Date().addingTimeInterval(offset)))
        }

        captureImage(png, 0)
        guard let starred = store.entries.first else {
            Issue.record("starred image missing")
            return
        }
        store.setStarred(true, for: starred.id)
        captureImage(png + Data([1]), 1)
        captureImage(png + Data([2]), 2)

        #expect(store.entries.contains { $0.id == starred.id })
        #expect(store.entries.filter { $0.kind == .image }.count == 2)
        #expect(store.entries.reduce(0) { $0 + $1.imageByteCount } <= limits.maxImageBytes)
    }

    @MainActor @Test func clipboardPasteFallbackAndPasteQueue() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString("first", forType: .string)
        #expect(store.captureNow(at: Date()))
        pasteboard.clearContents()
        pasteboard.setString("second", forType: .string)
        #expect(store.captureNow(at: Date().addingTimeInterval(1)))
        guard let first = store.entries.first(where: { $0.text == "first" }),
              let second = store.entries.first(where: { $0.text == "second" }) else {
            Issue.record("queue fixtures missing")
            return
        }
        store.enqueue(first.id)
        store.enqueue(second.id)

        var posted = false
        let outcome = store.pasteNext(accessibilityTrusted: true) {
            posted = true
            return true
        }
        #expect(outcome == .pasted)
        #expect(posted)
        #expect(pasteboard.string(forType: .string) == "first")

        try await Task.sleep(for: .milliseconds(350))
        #expect(pasteboard.string(forType: .string) == "second")

        let copied = store.pasteNext(accessibilityTrusted: false) { false }
        #expect(copied == .copiedOnly)
        #expect(store.queuedIDs.isEmpty)
    }

    @Test func sudoersTextIsValidatedExactAndFixed() {
        #expect(AwakeSudoers.validUserName("barnav") == "barnav")
        #expect(AwakeSudoers.validUserName("_user-1") == "_user-1")
        #expect(AwakeSudoers.validUserName("1user") == nil)
        #expect(AwakeSudoers.validUserName("User") == "User")
        #expect(AwakeSudoers.validUserName("user;rm") == nil)
        #expect(AwakeSudoers.validUserName("user name") == nil)

        let line = AwakeSudoers.line(forUserName: "barnav")
        #expect(line == "barnav ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n")
        #expect(AwakeSudoers.installAppleScript.contains(AwakeSudoers.installPrompt))
        #expect(AwakeSudoers.removeAppleScript.contains(AwakeSudoers.removePrompt))
        #expect(!AwakeSudoers.installAppleScript.contains(NSUserName()))
        #expect(AwakeSudoers.installScript.contains("/usr/sbin/visudo -cf"))
        #expect(AwakeSudoers.installScript.contains("/etc/sudoers.d/navring"))
    }

    @MainActor @Test func awakeInstallRunsVisudoBeforeSingleAdministratorPrompt() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = RecordingCommandRunner()
        let assertions = FakePowerAssertions()
        let controller = successfulController(runner: runner, assertions: assertions, folder: folder, installed: false)

        await controller.installLidMode()
        #expect(controller.lidModeInstallation == .installed)
        let calls = await runner.calls()
        #expect(calls.count == 2)
        #expect(calls[0].executable == "/usr/sbin/visudo")
        #expect(calls[0].arguments.first == "-cf")
        #expect(calls[0].arguments.last?.contains("navring-sudoers-") == true)
        #expect(calls[1].executable == "/usr/bin/osascript")
        #expect(calls[1].arguments == ["-e", AwakeSudoers.installAppleScript])

        let candidate = folder.appendingPathComponent("awake-sudoers/navring")
        let mode = try #require(FileManager.default.attributesOfItem(atPath: candidate.path)[.posixPermissions] as? NSNumber).intValue & 0o777
        #expect(mode == 0o600)
    }

    @MainActor @Test func awakeLidModeWritesMarkerUsesExactPmsetCommandsAndResets() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = RecordingCommandRunner()
        let assertions = FakePowerAssertions()
        let controller = successfulController(runner: runner, assertions: assertions, folder: folder, installed: true, lidEnabled: true)

        await controller.start(.indefinite)
        #expect(controller.isActive)
        #expect(FileManager.default.fileExists(atPath: controller.markerFile.path))
        await controller.stop()
        #expect(!controller.isActive)
        #expect(!FileManager.default.fileExists(atPath: controller.markerFile.path))

        let calls = await runner.calls()
        #expect(calls.map(\.executable) == ["/usr/bin/sudo", "/usr/bin/sudo"])
        #expect(calls[0].arguments == ["-n", "/usr/bin/pmset", "-a", "disablesleep", "1"])
        #expect(calls[1].arguments == ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
        #expect(assertions.counts() == (1, 1))
    }

    @MainActor @Test func awakeCountdownLowBatteryHeatAndCrashRecoveryStopIt() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        do {
            let runner = RecordingCommandRunner()
            let assertions = FakePowerAssertions()
            let box = DateBox(Date(timeIntervalSince1970: 1000))
            let controller = successfulController(runner: runner, assertions: assertions, folder: folder.appendingPathComponent("countdown"), now: box)
            await controller.start(.oneHour)
            box.advance(3601)
            await controller.tick()
            #expect(!controller.isActive)
            #expect(assertions.counts() == (1, 1))
        }

        do {
            let runner = RecordingCommandRunner()
            let assertions = FakePowerAssertions()
            let controller = successfulController(runner: runner, assertions: assertions, folder: folder.appendingPathComponent("battery"), battery: BatteryStatus(isOnBattery: true, percent: 14))
            await controller.start(.indefinite)
            await controller.powerCheckNow()
            #expect(!controller.isActive)
            #expect(assertions.counts() == (0, 0))
        }

        do {
            let runner = RecordingCommandRunner()
            let assertions = FakePowerAssertions()
            let controller = successfulController(runner: runner, assertions: assertions, folder: folder.appendingPathComponent("heat"), thermal: .serious)
            await controller.start(.indefinite)
            await controller.powerCheckNow()
            #expect(!controller.isActive)
            #expect(assertions.counts() == (0, 0))
        }

        do {
            let runner = RecordingCommandRunner()
            let assertions = FakePowerAssertions()
            let crashFolder = folder.appendingPathComponent("crash")
            let controller = successfulController(runner: runner, assertions: assertions, folder: crashFolder, installed: true)
            try FileManager.default.createDirectory(at: crashFolder, withIntermediateDirectories: true)
            try Data("crashed".utf8).write(to: controller.markerFile)
            await controller.recoverAfterCrashNow()
            #expect(!FileManager.default.fileExists(atPath: controller.markerFile.path))
            let calls = await runner.calls()
            #expect(calls.last?.executable == "/usr/bin/sudo")
            #expect(calls.last?.arguments.last == "0")
        }

        do {
            let runner = RecordingCommandRunner()
            let assertions = FakePowerAssertions()
            let synchronousRunner = RecordingSynchronousRunner()
            let quitFolder = folder.appendingPathComponent("quit")
            let controller = successfulController(runner: runner, assertions: assertions, synchronousRunner: synchronousRunner, folder: quitFolder, installed: true)
            try FileManager.default.createDirectory(at: quitFolder, withIntermediateDirectories: true)
            try Data("crashed".utf8).write(to: controller.markerFile)
            controller.stopForQuit()
            #expect(!FileManager.default.fileExists(atPath: controller.markerFile.path))
            #expect(synchronousRunner.executable == "/usr/bin/sudo")
            #expect(synchronousRunner.arguments == ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"])
        }
    }

    @Test func focusPlannerUsesOwnerOrderAndConvertsCoordinates() {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 1000
        let activePID = pid_t(42)
        let otherPID = pid_t(99)
        let visibleCG = CGRect(x: 20, y: 20, width: 500, height: 400)
        let windows = [
            FocusWindowInfo(number: 1, ownerPID: otherPID, layer: 0, bounds: visibleCG),
            FocusWindowInfo(number: 2, ownerPID: activePID, layer: 0, bounds: visibleCG),
        ]
        #expect(FocusWindowPlanner.frontWindow(in: windows, ownerPID: activePID, primaryScreenHeight: primaryHeight)?.number == 2)
        let tiny = FocusWindowInfo(number: 3, ownerPID: activePID, layer: 0, bounds: CGRect(x: 0, y: 0, width: 4, height: 4))
        let offscreen = FocusWindowInfo(number: 4, ownerPID: activePID, layer: 0, bounds: CGRect(x: -10000, y: -10000, width: 200, height: 200))
        #expect(FocusWindowPlanner.frontWindow(in: [tiny, offscreen, windows[1]], ownerPID: activePID, primaryScreenHeight: primaryHeight)?.number == 2)
        let cocoa = FocusWindowPlanner.cocoaRect(visibleCG, primaryScreenHeight: primaryHeight)
        #expect(cocoa.minX == 20)
        #expect(cocoa.maxY == primaryHeight - 20)
        #expect(!windows.contains { $0.ownerPID == 0 })
    }

    @Test func screenshotArgumentsAndConfiguredFolder() async throws {
        #expect(ScreenshotKind.area.arguments == ["-i", "-x"])
        #expect(ScreenshotKind.window.arguments == ["-w", "-x"])
        #expect(ScreenshotKind.screen.arguments == ["-x"])

        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let suiteName = "navring-screenshot-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(folder.path, forKey: "location")
        #expect(ScreenshotFolder.resolve(defaults: defaults) == folder)

        let png = try testPNGData()
        let runner = CreatingScreenshotRunner(pngData: png)
        let url = try await Screenshotter(runner: runner).capture(.area, into: folder, now: Date(timeIntervalSince1970: 0))
        #expect(url != nil)
        #expect(try Data(contentsOf: try #require(url)) == png)
        let invocation = await runner.invocation()
        #expect(invocation.0 == "/usr/sbin/screencapture")
        #expect(invocation.1.prefix(2).elementsEqual(["-i", "-x"]))
    }

    @Test func colourHexRoundTripAndNormalizing() {
        #expect(HexColor.normalized("#4a90d9") == "#4A90D9")
        #expect(HexColor.normalized("not-a-colour") == nil)
        let color = HexColor.color(from: "#4A90D9")
        #expect(color != nil)
        if let color { #expect(HexColor.hex(from: color) == "#4A90D9") }
    }

    @MainActor @Test func colourRecentsDeduplicateAndCap() {
        let suiteName = "navring-colour-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SystemColorStore(defaults: defaults)
        store.record("#4a90d9")
        store.record("#34C759")
        store.record("#4A90D9")
        store.record("not a colour")
        #expect(store.recentHexes == ["#4A90D9", "#34C759"])
        for index in 0..<20 { store.record(String(format: "#%02X0000", index)) }
        #expect(store.recentHexes.count == 8)
        #expect(store.recentHexes.first == "#130000")
    }

    @MainActor @Test func systemItemsExposeRequiredStarterActionsAndToggles() {
        func flatten(_ items: [RingItem]) -> [RingItem] { items + items.flatMap { flatten($0.children) } }
        let items = flatten(SystemModule.items)
        let ids = Set(items.map(\.id))
        for id in [
            "system.clipboard", "system.screenshot", "system.screenshot.area", "system.screenshot.window", "system.screenshot.screen",
            "system.focus", "system.awake", "system.awake.oneHour", "system.awake.threeHours", "system.awake.eightHours",
            "system.awake.indefinite", "system.awake.lidClosed", "system.darkMode", "system.missionControl", "system.lock",
            "system.mute", "system.emoji", "system.color",
        ] {
            #expect(ids.contains(id), "missing \(id)")
        }
        #expect(items.allSatisfy { $0.rings.contains(.starter) })
        #expect(items.first { $0.id == "system.clipboard" }?.isOn != nil)
        #expect(items.first { $0.id == "system.focus" }?.isOn != nil)
        #expect(items.first { $0.id == "system.awake" }?.isOn != nil)
        #expect(items.first { $0.id == "system.awake.lidClosed" }?.isOn != nil)
        #expect(items.first { $0.id == "system.darkMode" }?.isOn != nil)
        #expect(items.first { $0.id == "system.mute" }?.isOn != nil)
        let colour = items.first { $0.id == "system.color" }
        #expect(colour?.dynamicChildren != nil)
        #expect(colour?.dynamicChildren?(RingContext(urls: [], ring: .starter, point: .zero, frontApp: nil)).first?.id == "system.color.pick")
        #expect(SystemModule.settings.count == 2)
        #expect(SystemModule.snapshots.count == 6)
        #expect(LockAction.lockScreenScript == "tell application \"System Events\" to key code 12 using {control down, command down}")
    }
}
