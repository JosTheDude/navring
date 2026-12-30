import AppKit
import Carbon.HIToolbox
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
    var status: Int32 = 0

    func runSynchronously(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        self.executable = executable
        self.arguments = arguments
        return CommandResult(status: status, stdout: "", stderr: "")
    }
}

/// Behaves like a real process: slow to turn on, and refuses to start in a cancelled task.
private actor SlowPmsetRunner: CommandRunning {
    private(set) var finished: [String] = []

    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        try Task.checkCancellation()
        let value = arguments.last ?? ""
        if value == "1" { try await Task.sleep(for: .milliseconds(150)) }
        finished.append(value)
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
    runner: any CommandRunning,
    assertions: FakePowerAssertions,
    synchronousRunner: any SynchronousCommandRunning = ProcessCommandRunner(),
    folder: URL,
    installed: Bool = true,
    lidEnabled: Bool = false,
    battery: BatteryStatus = BatteryStatus(isOnBattery: false, percent: 100),
    thermal: ProcessInfo.ThermalState = .nominal,
    now: DateBox? = nil
) -> AwakeController {
    let suiteName = "\(NSTemporaryDirectory())navring-awake-tests-\(UUID().uuidString)"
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
        notify: { _, _, _ in }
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
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        let reloaded = ClipboardStore(folder: folder, pasteboard: uniquePasteboard())
        #expect(reloaded.entries.count == 1)
        #expect(reloaded.entries.first?.text == "hello clipboard")
    }

    @MainActor @Test func clipboardPanelWorksFromTheKeyboard() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { nil })
        for (age, text) in ["alpha", "https://example.com", "beta"].enumerated() {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            store.captureNow(at: Date().addingTimeInterval(-60 + Double(age)))
        }
        let browser = ClipboardBrowser(store: store)
        var pasted: [String] = [], closed = 0
        browser.paste = { pasted.append($0.text ?? "") }
        browser.pasteNext = { pasted.append("next") }
        browser.close = { closed += 1 }
        func press(_ code: Int, _ letter: String = "", _ modifiers: NSEvent.ModifierFlags = [], repeated: Bool = false) -> Bool {
            browser.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                            characters: letter, charactersIgnoringModifiers: letter, isARepeat: repeated, keyCode: UInt16(code))!)
        }
        let (up, down, tab, enter, escape, one, two) = (kVK_UpArrow, kVK_DownArrow, kVK_Tab, kVK_Return, kVK_Escape, kVK_ANSI_1, kVK_ANSI_2)

        #expect(browser.visible.map(\.text) == ["beta", "https://example.com", "alpha"])
        #expect(press(up) && browser.selected?.text == "beta")
        #expect(press(down, "", [.numericPad, .function]) && press(enter) && pasted == ["https://example.com"])
        #expect(press(enter, repeated: true) && pasted.count == 1)
        #expect(press(two, "2", .command) && press(one, "1", .command) && pasted.suffix(2) == ["https://example.com", "beta"])
        #expect(!press(kVK_ANSI_A, "a") && !press(kVK_ANSI_V, "v", .command) && !press(kVK_Delete, "", .command))

        browser.search = "ALPH"
        #expect(browser.visible.count == 1 && browser.selected?.text == "alpha")
        #expect(press(escape) && browser.search.isEmpty && closed == 0)
        #expect(press(tab, "", .shift) && browser.filter == .file && browser.visible.isEmpty && browser.selected == nil)
        #expect(press(down) && press(enter) && pasted.count == 3)
        #expect(press(escape) && press(escape) && closed == 1)

        #expect(press(down) && press(kVK_ANSI_X, "x", .control))
        #expect(browser.visible.count == 2 && browser.selected?.text == "alpha")
        #expect(press(kVK_ANSI_P, "p", .command) && store.entries.last?.starred == true)
        #expect(press(enter, "", .command) && press(enter) && pasted.last == "next")
        #expect(press(enter, "", .command) && store.queuedIDs.isEmpty)
    }

    @Test func clipboardPanelStaysOnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let margin = ClipboardPanel.margin
        for point in [CGPoint.zero, CGPoint(x: 1440, y: 875), CGPoint(x: 700, y: 400), nil] {
            #expect(screen.contains(ClipboardPanel.frame(around: point, in: screen).insetBy(dx: margin, dy: margin)))
        }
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

        // The first item stays on the clipboard until the next one is asked for.
        try await Task.sleep(for: .milliseconds(400))
        #expect(pasteboard.string(forType: .string) == "first")

        let copied = store.pasteNext(accessibilityTrusted: false) { false }
        #expect(copied == .copiedOnly)
        #expect(pasteboard.string(forType: .string) == "second")
        #expect(store.queuedIDs.isEmpty)
    }

    @Test func sudoersRuleIsExactAndRootRunsNothingFromDisk() async throws {
        let line = AwakeSudoers.line(uid: 501)
        #expect(line == "#501 ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("navring-rule-\(UUID().uuidString)")
        try Data((line + "\n").utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try await ProcessCommandRunner().run("/usr/sbin/visudo", ["-cf", file.path]).status == 0)

        let command = AwakeSudoers.installCommand(uid: 501)
        #expect(try await ProcessCommandRunner().run("/bin/sh", ["-n", "-c", command]).status == 0)
        #expect(!command.contains("\"") && !command.contains("\\")) // would break out of the AppleScript string
        for script in [AwakeSudoers.installAppleScript(uid: 501), AwakeSudoers.removeAppleScript] {
            #expect(!script.contains("HOME") && !script.contains("/Users") && !script.contains("Application Support"))
        }
    }

    @MainActor @Test func awakeInstallUsesOneAdministratorPrompt() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = RecordingCommandRunner()
        let controller = successfulController(runner: runner, assertions: FakePowerAssertions(), folder: folder, installed: false)

        await controller.installLidMode()
        #expect(controller.lidModeInstallation == .installed)
        let calls = await runner.calls()
        #expect(calls.count == 1)
        #expect(calls.first?.executable == "/usr/bin/osascript")
        #expect(calls.first?.arguments == ["-e", AwakeSudoers.installAppleScript(uid: getuid())])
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

    @MainActor @Test func awakeTimerResetsLidSleepWhenTheSessionExpires() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = SlowPmsetRunner()
        let box = DateBox(Date(timeIntervalSince1970: 1000))
        let controller = successfulController(runner: runner, assertions: FakePowerAssertions(), folder: folder, lidEnabled: true, now: box)
        await controller.start(.oneHour)
        box.advance(3601)
        // Its own timer ends the session, and ending it cancels that timer.
        for _ in 0..<60 where controller.isActive { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!controller.isActive)
        #expect(await runner.finished == ["1", "0"])
        #expect(!FileManager.default.fileExists(atPath: controller.markerFile.path))
    }

    @MainActor @Test func awakeStopDuringASlowStartStillEndsWithSleepRestored() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = SlowPmsetRunner()
        let controller = successfulController(runner: runner, assertions: FakePowerAssertions(), folder: folder, lidEnabled: true)
        let start = Task { await controller.start(.indefinite) }
        try await Task.sleep(for: .milliseconds(50))
        await controller.stop()
        await start.value
        #expect(!controller.isActive)
        #expect(await runner.finished == ["1", "0"])
        #expect(!FileManager.default.fileExists(atPath: controller.markerFile.path))
    }

    @MainActor @Test func awakeKeepsTheRecoveryMarkerWhenTheResetAtQuitFails() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let synchronousRunner = RecordingSynchronousRunner()
        synchronousRunner.status = 1
        let controller = successfulController(runner: RecordingCommandRunner(), assertions: FakePowerAssertions(), synchronousRunner: synchronousRunner, folder: folder)
        try Data("active".utf8).write(to: controller.markerFile)
        controller.stopForQuit()
        #expect(FileManager.default.fileExists(atPath: controller.markerFile.path))
    }

    @MainActor @Test func clipboardIgnoresWhatWasCopiedWhileOff() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard)
        store.isPaused = true
        pasteboard.clearContents()
        pasteboard.setString("while paused", forType: .string)
        store.isPaused = false
        #expect(!store.captureNow())
        pasteboard.clearContents()
        pasteboard.setString("while stopped", forType: .string)
        store.startMonitoring(pollInterval: .seconds(60))
        defer { store.stopMonitoring() }
        #expect(!store.captureNow())
        #expect(store.entries.isEmpty)
    }

    @MainActor @Test func clipboardPausedBeforeTheSwitchesWereMergedStaysOff() throws {
        let suite = "\(NSTemporaryDirectory())navring-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ClipboardCenter.recordingIsOn(defaults))
        defaults.set(true, forKey: "system.clipboard.paused")
        #expect(!ClipboardCenter.recordingIsOn(defaults))
        defaults.set(true, forKey: "system.clipboard.enabled")
        #expect(ClipboardCenter.recordingIsOn(defaults))
    }

    @MainActor @Test func clipboardExcludesACopyMadeJustBeforeSwitchingApps() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        var front = "com.example.vault"
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, excludedBundleIDs: ["com.example.vault"], sourceBundleID: { front })
        store.captureNow()
        pasteboard.clearContents()
        pasteboard.setString("from the vault", forType: .string)
        front = "com.example.notes"
        #expect(!store.captureNow())
        pasteboard.clearContents()
        pasteboard.setString("from notes", forType: .string)
        #expect(store.captureNow())
        #expect(store.entries.map(\.text) == ["from notes"])
    }

    @MainActor @Test func clipboardDropsAReadThatChangedHalfway() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        var swap = false
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { nil })
        store.beforeRead = {
            guard swap else { return }
            swap = false
            pasteboard.clearContents()
            pasteboard.setString("secret", forType: .string)
            pasteboard.setString("", forType: ClipboardStore.concealedType)
        }
        pasteboard.clearContents()
        pasteboard.setString("ordinary", forType: .string)
        swap = true
        #expect(!store.captureNow())
        #expect(!store.captureNow())
        #expect(store.entries.isEmpty)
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
        let suiteName = "\(NSTemporaryDirectory())navring-screenshot-test-\(UUID().uuidString)"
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
        let suiteName = "\(NSTemporaryDirectory())navring-colour-test-\(UUID().uuidString)"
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

/// Refuses to let the Mac sleep again until told otherwise.
private actor StubbornPmsetRunner: CommandRunning {
    private var refusing = true
    func relent() { refusing = false }
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        CommandResult(status: arguments.last == "0" && refusing ? 1 : 0, stdout: "", stderr: "")
    }
}

extension SystemTests {
    @MainActor @Test func quittingWaitsForASlowStartAndResetsLast() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = SlowPmsetRunner()
        let controller = successfulController(runner: runner, assertions: FakePowerAssertions(), folder: folder, lidEnabled: true)
        let start = Task { await controller.start(.indefinite) }
        for _ in 0..<500 where !controller.needsStopBeforeQuit { try await Task.sleep(for: .milliseconds(5)) }
        #expect(controller.needsStopBeforeQuit)
        // Quitting now would let the "on" land last
        #expect(await controller.stopBeforeQuit(within: .zero) == false)
        #expect(await controller.stopBeforeQuit())
        await start.value
        await controller.start(.indefinite)
        #expect(await runner.finished == ["1", "0"])
        #expect(!controller.needsStopBeforeQuit)
    }

    @MainActor @Test func aFailedResetStaysVisibleAndIsTriedAgain() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let runner = StubbornPmsetRunner()
        var notes: [String] = []
        let defaults = try #require(UserDefaults(suiteName: "\(NSTemporaryDirectory())navring-awake-tests-\(UUID().uuidString)"))
        defaults.set(true, forKey: "system.awake.lidClosed")
        let battery = BatteryBox()
        let controller = AwakeController(
            runner: runner, assertions: FakePowerAssertions(), battery: { battery.value }, thermal: { .nominal }, defaults: defaults,
            supportFolder: folder, initiallyInstalled: true, retryDelay: .milliseconds(30), notify: { title, _, _ in notes.append(title) }
        )
        await controller.start(.indefinite)
        battery.value = BatteryStatus(isOnBattery: true, percent: 5)
        await controller.powerCheckNow()
        #expect(controller.sleepStillDisabled)
        #expect(!notes.contains("Keep Awake stopped"))
        #expect(FileManager.default.fileExists(atPath: controller.markerFile.path))
        await runner.relent()
        for _ in 0..<100 where controller.sleepStillDisabled { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!controller.sleepStillDisabled)
        #expect(!FileManager.default.fileExists(atPath: controller.markerFile.path))
    }

    @MainActor @Test func keepAwakeSaysWhatEachPressDid() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = try #require(UserDefaults(suiteName: "\(NSTemporaryDirectory())navring-awake-tests-\(UUID().uuidString)"))
        var notes: [String] = []
        let battery = BatteryBox()
        let controller = AwakeController(
            runner: StubbornPmsetRunner(), assertions: FakePowerAssertions(), battery: { battery.value }, thermal: { .nominal },
            defaults: defaults, supportFolder: folder, initiallyInstalled: true,
            notify: { title, _, isProblem in notes.append(isProblem ? "problem: \(title)" : title) }
        )
        func press(expecting count: Int) async throws {
            controller.select(.indefinite)
            for _ in 0..<100 where notes.count < count { try await Task.sleep(for: .milliseconds(10)) }
        }
        try await press(expecting: 1)
        try await press(expecting: 2)
        battery.value = BatteryStatus(isOnBattery: true, percent: 5)
        try await press(expecting: 3)
        #expect(notes == ["Keep Awake is on", "Keep Awake is off", "problem: Keep Awake is unavailable"])
    }

    @MainActor @Test func clipboardExclusionsCountEveryAppThatCouldHaveCopied() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        var front = "com.example.vault"
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, excludedBundleIDs: ["com.example.vault"], sourceBundleID: { front })
        // An excluded app that claims to be another one
        pasteboard.clearContents()
        pasteboard.declareTypes([ClipboardStore.sourceType, .string], owner: nil)
        pasteboard.setString("com.example.notes", forType: ClipboardStore.sourceType)
        pasteboard.setString("secret", forType: .string)
        #expect(!store.captureNow())
        front = "com.example.notes"
        store.captureNow()
        // An excluded app that came and went between two reads
        store.noteActivated("com.example.vault")
        pasteboard.clearContents()
        pasteboard.setString("also secret", forType: .string)
        #expect(!store.captureNow())
        pasteboard.clearContents()
        pasteboard.setString("fine", forType: .string)
        #expect(store.captureNow())
        #expect(store.entries.map(\.text) == ["fine"])
    }

    @MainActor @Test func oneDamagedClipboardEntryDoesNotCostTheRest() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard(), file = folder.appendingPathComponent("entries.json")
        func damaged() -> Int {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("entries damaged") }.count
        }
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { nil })
        for text in ["keep me", "broken"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            store.captureNow()
        }
        store.setStarred(true, for: try #require(store.entries.last).id)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        json[0]["kind"] = "hologram"
        try JSONSerialization.data(withJSONObject: json).write(to: file)

        let reloaded = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { nil })
        reloaded.limits = ClipboardLimits()
        #expect(reloaded.entries.map(\.text) == ["keep me"])
        #expect(reloaded.loadProblem != nil)
        #expect(damaged() == 1)
        #expect(ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { nil }).entries.count == 1)
        // It may hold starred entries, so only Clear all deletes it. A second damaged file does not replace the first.
        reloaded.clear(includeStarred: false)
        try Data("nonsense".utf8).write(to: file)
        let again = ClipboardStore(folder: folder, pasteboard: pasteboard, sourceBundleID: { nil })
        #expect(damaged() == 2)
        let orphan = folder.appendingPathComponent("images/\(UUID().uuidString).png")
        try Data("private".utf8).write(to: orphan)
        again.clear(includeStarred: true)
        #expect(damaged() == 0)
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
    }

    @MainActor @Test func aClipboardIndexCannotDeleteFilesElsewhere() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = folder.appendingPathComponent("history"), outside = folder.appendingPathComponent("mine.png")
        try Data("mine".utf8).write(to: outside)
        let pasteboard = uniquePasteboard(), file = history.appendingPathComponent("entries.json")
        let store = ClipboardStore(folder: history, pasteboard: pasteboard, sourceBundleID: { nil })
        pasteboard.clearContents()
        pasteboard.setString("text", forType: .string)
        store.captureNow()
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        json[0]["kind"] = "image"
        json[0]["imageFileName"] = "../../mine.png"
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        let reloaded = ClipboardStore(folder: history, pasteboard: pasteboard, sourceBundleID: { nil })
        #expect(reloaded.entries.isEmpty)
        #expect(reloaded.loadProblem != nil)
        reloaded.clear(includeStarred: true)
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }

    @MainActor @Test func everyClipboardItemCanNameAnExcludedSource() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, excludedBundleIDs: ["com.example.vault"], sourceBundleID: { "com.example.editor" })
        let items = ["com.example.editor", "com.example.vault"].map { source in
            let item = NSPasteboardItem()
            item.setString(folder.appendingPathComponent(source).absoluteString, forType: .fileURL)
            item.setString(source, forType: ClipboardStore.sourceType)
            return item
        }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        #expect(!store.captureNow())
        #expect(store.entries.isEmpty)
    }

    @MainActor @Test func aQueuedCopyWithAMissingFileStaysInTheQueue() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let files = ["a.txt", "b.txt"].map { folder.appendingPathComponent($0) }
        for file in files { try Data("x".utf8).write(to: file) }
        let store = ClipboardStore(folder: folder.appendingPathComponent("history"), pasteboard: pasteboard, sourceBundleID: { nil })
        pasteboard.clearContents()
        pasteboard.writeObjects(files.map { $0 as NSURL })
        store.captureNow()
        store.enqueue(try #require(store.entries.first).id)
        try FileManager.default.removeItem(at: files[0])
        let before = pasteboard.changeCount
        #expect(store.pasteNext(accessibilityTrusted: false, postPaste: { false }) == .unavailable)
        #expect(store.queuedIDs.count == 1)
        #expect(pasteboard.changeCount == before)
    }

    @MainActor @Test func evictedClipboardEntriesLeaveThePasteQueue() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pasteboard = uniquePasteboard()
        let store = ClipboardStore(folder: folder, pasteboard: pasteboard, limits: ClipboardLimits(maxEntries: 2), sourceBundleID: { nil })
        let start = Date()
        for (index, text) in ["first", "second", "third"].enumerated() {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            store.captureNow(at: start.addingTimeInterval(Double(index)))
            store.enqueue(try #require(store.entries.first).id)
        }
        #expect(store.queuedIDs.count == 2)
        #expect(store.pasteNext(accessibilityTrusted: false, postPaste: { false }) == .copiedOnly)
        // Nothing new is copied, but time passes
        store.captureNow(at: start.addingTimeInterval(store.limits.maxAge + 10))
        #expect(!store.entries.contains { $0.text == "third" })
        #expect(store.queuedIDs.isEmpty)
    }
}

private final class BatteryBox: @unchecked Sendable {
    var value = BatteryStatus(isOnBattery: false, percent: 100)
}

private struct RefusingRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult { CommandResult(status: 1, stdout: "", stderr: "User canceled.") }
}

extension SystemTests {
    @MainActor @Test func removingLidModeCanBeTriedAgain() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = AwakeController(
            runner: RefusingRunner(), assertions: FakePowerAssertions(), defaults: try #require(UserDefaults(suiteName: "\(NSTemporaryDirectory())navring-awake-tests-\(UUID().uuidString)")),
            supportFolder: folder, initiallyInstalled: true, notify: { _, _, _ in }
        )
        await controller.removeLidMode()
        #expect(controller.lidModeInstallation == .installed && controller.statusDetail != nil)
    }
}
