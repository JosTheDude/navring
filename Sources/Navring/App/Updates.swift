import AppKit

/// Asks GitHub for the newest release. It never downloads or installs anything: it opens the release page.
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

    private let current: String
    private let defaults: UserDefaults
    private let fetch: (URLRequest) async throws -> (Data, URLResponse)
    private let announce: @MainActor (String) -> Void
    private var timer: Timer?

    init(current: String = appVersion ?? "0",
         defaults: UserDefaults = .standard,
         fetch: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) },
         announce: @escaping @MainActor (String) -> Void = { Jobs.note("Navring \($0) is out", detail: "Get it from the menu bar menu.") }) {
        self.current = current
        self.defaults = defaults
        self.fetch = fetch
        self.announce = announce
        latest = defaults.string(forKey: "updates.latest")
        checksDaily = defaults.object(forKey: "updates.daily") as? Bool ?? true
    }

    var available: String? {
        latest.flatMap { Self.isNewer($0, than: current) ? $0 : nil }
    }

    func start() {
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
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/JosTheDude/navring/releases/latest")!)
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await fetch(request)
            let found = try Self.version(from: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
            let isNews = found != latest
            latest = found
            defaults.set(Date(), forKey: "updates.lastCheck")
            status = .upToDate
            if quietly, isNews, let available { announce(available) }
        } catch {
            status = quietly ? .idle : .failed
        }
    }

    func openReleasePage() {
        NSWorkspace.shared.open(URL(string: "https://github.com/JosTheDude/navring/releases/latest")!)
    }

    /// Nil when nothing has been released yet, which GitHub answers with 404.
    nonisolated static func version(from data: Data, status: Int) throws -> String? {
        struct Release: Decodable { let tag_name: String }
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
        guard tag.range(of: #"\Av?[0-9]{1,6}(\.[0-9]{1,6}){0,3}\z"#, options: .regularExpression) != nil else { throw URLError(.cannotParseResponse) }
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }
}
