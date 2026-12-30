import AppKit

/// Asks GitHub for the newest release. It downloads and installs one only when the person asks for it.
@MainActor final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    nonisolated static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    enum Status: Equatable { case idle, checking, upToDate, failed }

    @Published private(set) var status = Status.idle
    /// The newest release seen, kept so that a restart still offers it.
    @Published private(set) var latest: String? {
        didSet { defaults.set(latest, forKey: "updates.latest") }
    }
    @Published var checksDaily: Bool {
        didSet {
            defaults.set(checksDaily, forKey: "updates.daily")
            if checksDaily { checkIfDue() }
        }
    }
    /// Starts on for people who run a beta, and stays on when the finished version replaces it.
    @Published var includesBetas: Bool {
        didSet {
            defaults.set(includesBetas, forKey: "updates.betas")
            Task { await check() }
        }
    }

    @Published private(set) var isInstalling = false
    /// A version that has replaced the app on disk while this older one still runs.
    @Published private(set) var installed: String?
    /// Set while quitting to open the new version.
    var isRestarting = false

    private let current: String
    private let defaults: UserDefaults
    private let fetch: (URLRequest) async throws -> (Data, URLResponse)
    private let announce: @MainActor (String) -> Void
    private var timer: Timer?

    init(current: String = appVersion ?? "0",
         defaults: UserDefaults = .standard,
         fetch: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) },
         announce: @escaping @MainActor (String) -> Void = { Jobs.note("Navring \($0) is out", detail: "Update from the menu bar menu.") }) {
        self.current = current
        self.defaults = defaults
        self.fetch = fetch
        self.announce = announce
        latest = defaults.string(forKey: "updates.latest")
        checksDaily = defaults.object(forKey: "updates.daily") as? Bool ?? true
        includesBetas = defaults.object(forKey: "updates.betas") as? Bool ?? Self.isBeta(current)
        if includesBetas { defaults.set(true, forKey: "updates.betas") }
    }

    var available: String? {
        latest.flatMap { Self.isNewer($0, than: current) && (includesBetas || !Self.isBeta($0)) ? $0 : nil }
    }

    func start() {
        if defaults.string(forKey: "updates.installed") == current { Jobs.note("Navring \(current) is installed") }
        defaults.removeObject(forKey: "updates.installed")
        checkIfDue()
        // Hourly, because a day-long timer would lose count while the Mac sleeps.
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in Task { @MainActor in self?.checkIfDue() } }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if isRestarting { UpdateInstaller()?.reopenAfterQuit() }
    }

    var isDue: Bool {
        guard checksDaily else { return false }
        guard let last = defaults.object(forKey: "updates.lastCheck") as? Date else { return true }
        return abs(last.timeIntervalSinceNow) >= 24 * 3600
    }

    private func checkIfDue() {
        if isDue { Task { await check(quietly: true) } }
    }

    /// A quiet check says nothing about failing, and announces each release once.
    func check(quietly: Bool = false) async {
        guard status != .checking else { return }
        status = .checking
        do {
            // GitHub's website, because its API allows 60 requests an hour for everyone who shares an address.
            // "latest" leads to the newest finished release, and the feed lists the newest ten, betas included.
            var request = URLRequest(url: URL(string: "https://github.com/JosTheDude/navring/releases\(includesBetas ? ".atom" : "/latest")")!)
            if !includesBetas { request.httpMethod = "HEAD" }
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await fetch(request)
            // A network's sign-in page answers too, from another address
            guard (response as? HTTPURLResponse)?.statusCode == 200, let url = response.url, url.host == "github.com" else { throw URLError(.badServerResponse) }
            let found = Self.newest(in: includesBetas ? String(decoding: data, as: UTF8.self) : "href=\"\(url.absoluteString)\"")
            let isNews = found != latest
            latest = found
            defaults.set(Date(), forKey: "updates.lastCheck")
            status = .upToDate
            if quietly, isNews, let available { announce(available) }
        } catch {
            status = quietly ? .idle : .failed
        }
    }

    /// Installs the available version and restarts. A copy that cannot replace itself opens the download page instead.
    func update() {
        guard let version = available, !isInstalling else { return }
        if installed == version { return restart() }
        guard let installer = UpdateInstaller() else { return openReleasePage() }
        isInstalling = true
        Jobs.run("Updating to Navring \(version)", ended: { [self] succeeded in
            isInstalling = false
            guard succeeded else { return }
            installed = version
            defaults.set(version, forKey: "updates.installed")
            restart()
        }) { _ in
            try await installer.install(version)
            return JobResult(message: "Navring \(version) is ready")
        }
    }

    /// Never ends work in progress: the new version waits until the person asks again.
    private func restart() {
        guard AppDelegate.unsaved(in: NSApp.windows, isHidden: NSApp.isHidden) == nil,
              !ToastCenter.shared.toasts.contains(where: { $0.state == .working }) else {
            return Jobs.warn("Finish your open work first", detail: "Then restart Navring from its menu bar menu.")
        }
        isRestarting = true
        NSApp.terminate(nil)
    }

    private func openReleasePage() {
        let page = available.map { "tag/v\($0)" } ?? "latest"
        NSWorkspace.shared.open(URL(string: "https://github.com/JosTheDude/navring/releases/\(page)")!)
    }

    /// The newest version among the release links in a page. Nil when there are none.
    nonisolated static func newest(in page: String) -> String? {
        page.matches(of: #/href="https://github\.com/JosTheDude/navring/releases/tag/v([0-9]{1,6}(?:\.[0-9]{1,6}){0,3}(?:-beta\.[0-9]{1,6})?)"/#)
            .map { String($0.1) }
            .max { isNewer($1, than: $0) }
    }

    nonisolated static func isBeta(_ version: String) -> Bool { version.contains("-") }

    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        let new = version.split(separator: "-", maxSplits: 1), old = current.split(separator: "-", maxSplits: 1)
        let numbers = (new.first ?? "").compare(old.first ?? "", options: .numeric)
        // The finished 0.2.0 comes after 0.2.0-beta.3
        if numbers == .orderedSame, isBeta(version) != isBeta(current) { return isBeta(current) }
        return version.compare(current, options: .numeric) == .orderedDescending
    }
}
