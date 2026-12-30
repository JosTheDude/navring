import Foundation
import Security

/// Replaces a copy of Navring with a newer release that the same certificate signed.
struct UpdateInstaller: @unchecked Sendable { // a SecRequirement never changes
    let app: URL
    /// What the new copy's signature has to satisfy: the same rule macOS uses to keep permissions across updates.
    let requirement: SecRequirement

    func install(_ version: String) async throws {
        let url = URL(string: "https://github.com/JosTheDude/navring/releases/download/v\(version)/Navring-\(version).zip")!
        let (zip, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: zip) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ToolError("GitHub doesn't have Navring \(version) ready to download. Try again later.") }
        try await install(version, from: zip)
    }

    func install(_ version: String, from zip: URL) async throws {
        // On the same disk as the app, so the swap is a rename
        let scratch = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let unzipped = try await ProcessCommandRunner().run("/usr/bin/ditto", ["-x", "-k", zip.path, scratch.path])
        guard unzipped.status == 0 else { throw ToolError("The download is damaged. Try again.") }
        let new = scratch.appendingPathComponent("Navring.app", isDirectory: true)
        try verify(new, version: version)
        try Task.checkCancellation()
        // Without the old copy's metadata: its "downloaded" mark would make macOS block the new one
        _ = try FileManager.default.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)
    }

    private func verify(_ new: URL, version: String) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw ToolError("The download isn't signed by the maker of this copy, so it was not installed.")
        }
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        // An older release is signed too
        guard info?["CFBundleShortVersionString"] as? String == version else { throw ToolError("The download is not Navring \(version), so it was not installed.") }
        let needed = info?["LSMinimumSystemVersion"] as? String ?? "0"
        let parts = needed.split(separator: ".").map { Int($0) ?? 0 } + [0, 0, 0]
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])) else {
            throw ToolError("Navring \(version) needs macOS \(needed) or later.")
        }
    }

    /// Opens the app again once this process has ended.
    func reopenAfterQuit() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.1; done; exec open \"$1\"", String(getpid()), app.path]
        try? process.run()
    }
}

extension UpdateInstaller {
    /// Nil when this copy cannot replace itself: a development build without a certificate, one that macOS runs from
    /// a hidden read-only place because it was never moved out of Downloads, or one in a folder this account cannot change.
    init?(replacing app: URL = Bundle.main.bundleURL) {
        var code: SecStaticCode?, rule: SecRequirement?, text: CFString?
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path),
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(code, [], &rule) == errSecSuccess, let rule,
              SecRequirementCopyString(rule, [], &text) == errSecSuccess, (text as String?)?.contains("certificate") == true else { return nil }
        self.init(app: app, requirement: rule)
    }
}
