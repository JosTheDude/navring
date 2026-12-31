import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

enum CustomSliceKind: String, Codable, CaseIterable, Identifiable {
    case app, website, folder, shortcut
    var id: String { rawValue }

    var title: String {
        switch self {
        case .app: "App"
        case .website: "Website"
        case .folder: "Folder"
        case .shortcut: "Shortcut"
        }
    }

    var symbol: String {
        switch self {
        case .app: "app"
        case .website: "globe"
        case .folder: "folder"
        case .shortcut: "command.square"
        }
    }
}

struct CustomSlice: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var kind: CustomSliceKind
    var payload: String
    var rings: Set<RingKind>

    init(id: String = "custom.\(UUID().uuidString.lowercased())", title: String, kind: CustomSliceKind, payload: String, rings: Set<RingKind>) {
        self.id = id
        self.title = title
        self.kind = kind
        self.payload = payload
        self.rings = rings
    }
}

@MainActor final class RingSettings: ObservableObject {
    static let shared = RingSettings()

    @Published var holdDelay: Double {
        didSet { defaults.set(holdDelay, forKey: "ring.holdDelay") }
    }
    @Published private var keys: [RingShortcut: ModifierState] = [:]
    @Published var offerFinderSelection: Bool {
        didSet { defaults.set(offerFinderSelection, forKey: "ring.offerFinderSelection") }
    }
    @Published var showsLabels: Bool {
        didSet { defaults.set(showsLabels, forKey: "ring.showsLabels") }
    }
    /// The small ring has icons only. The name of the slice under the pointer shows in the middle.
    @Published var isSmall: Bool {
        didSet { defaults.set(isSmall, forKey: "ring.isSmall") }
    }
    @Published var pull: RingPull {
        didSet { defaults.set(pull.rawValue, forKey: "ring.pull") }
    }
    @Published var pullOpensSubmenus: Bool {
        didSet { defaults.set(pullOpensSubmenus, forKey: "ring.pullOpensSubmenus") }
    }
    @Published var pausedUntil: Date? {
        didSet { defaults.set(pausedUntil, forKey: "ring.pausedUntil") }
    }
    @Published private(set) var customSlices: [CustomSlice] {
        didSet { save(customSlices, key: "ring.customSlices") }
    }
    @Published private(set) var userLayouts: [String: [String]] {
        didSet { save(userLayouts, key: "ring.userLayouts") }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        holdDelay = defaults.object(forKey: "ring.holdDelay") == nil ? 0.55 : defaults.double(forKey: "ring.holdDelay")
        offerFinderSelection = defaults.bool(forKey: "ring.offerFinderSelection")
        showsLabels = defaults.object(forKey: "ring.showsLabels") == nil ? true : defaults.bool(forKey: "ring.showsLabels")
        isSmall = defaults.bool(forKey: "ring.isSmall")
        pull = defaults.string(forKey: "ring.pull").flatMap(RingPull.init) ?? .short
        pullOpensSubmenus = defaults.object(forKey: "ring.pullOpensSubmenus") == nil ? true : defaults.bool(forKey: "ring.pullOpensSubmenus")
        pausedUntil = defaults.object(forKey: "ring.pausedUntil") as? Date
        customSlices = Self.load([CustomSlice].self, defaults: defaults, key: "ring.customSlices") ?? []
        userLayouts = Self.load([String: [String]].self, defaults: defaults, key: "ring.userLayouts") ?? [:]
        for shortcut in [RingShortcut.drag, .starter] {
            let saved = ModifierState(rawValue: defaults.integer(forKey: shortcut.defaultsKey))
            if shortcut.problem(with: saved) == nil { keys[shortcut] = saved }
        }
    }

    func keys(for shortcut: RingShortcut) -> ModifierState { keys[shortcut] ?? shortcut.defaultKeys }

    func setKeys(_ new: ModifierState, for shortcut: RingShortcut) {
        keys[shortcut] = new
        defaults.set(new.rawValue, forKey: shortcut.defaultsKey)
    }

    var isPaused: Bool {
        guard let pausedUntil else { return false }
        if pausedUntil > Date() { return true }
        self.pausedUntil = nil
        return false
    }

    func pauseForOneHour() {
        pausedUntil = Date().addingTimeInterval(3600)
    }

    func resume() {
        pausedUntil = nil
    }

    func layout(for kind: RingKind) -> [String]? {
        userLayouts[kind.rawValue]
    }

    func setLayout(_ ids: [String], for kind: RingKind) {
        var layouts = userLayouts
        layouts[kind.rawValue] = ids
        userLayouts = layouts
    }

    func resetLayout(for kind: RingKind) {
        var layouts = userLayouts
        layouts.removeValue(forKey: kind.rawValue)
        userLayouts = layouts
    }

    func effectiveLayout(for kind: RingKind, defaultIDs: [String]) -> [String] {
        layout(for: kind) ?? defaultIDs
    }

    func addCustomSlice(_ slice: CustomSlice) {
        customSlices.append(slice)
    }

    func updateCustomSlice(_ slice: CustomSlice) {
        guard let index = customSlices.firstIndex(where: { $0.id == slice.id }) else { return }
        customSlices[index] = slice
        var layouts = userLayouts
        for ring in RingKind.allCases where !slice.rings.contains(ring) {
            layouts[ring.rawValue]?.removeAll { $0 == slice.id }
        }
        userLayouts = layouts
    }

    func deleteCustomSlice(_ slice: CustomSlice) {
        customSlices.removeAll { $0.id == slice.id }
        var layouts = userLayouts
        for key in layouts.keys {
            layouts[key]?.removeAll { $0 == slice.id }
        }
        userLayouts = layouts
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

enum PermissionStatus {
    static var accessibilityTrusted: Bool { AXIsProcessTrusted() }
}

enum CustomIconProvider {
    private static let memoryCache = NSCache<NSString, NSImage>()

    private static var cacheFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Navring/Website Icons", isDirectory: true)
    }

    static func image(for slice: CustomSlice) -> NSImage? {
        let key = "\(slice.kind.rawValue)|\(slice.payload)" as NSString
        if let cached = memoryCache.object(forKey: key) { return cached }
        let image: NSImage?
        switch slice.kind {
        case .app, .folder:
            image = resized(NSWorkspace.shared.icon(forFile: slice.payload), side: 64)
        case .website:
            guard let url = URL(string: slice.payload), url.host != nil else { return nil }
            let file = cacheFile(for: url)
            guard let data = try? Data(contentsOf: file) else { return nil }
            image = decodeIcon(data).flatMap { resized($0, side: 64) }
        case .shortcut:
            image = nil
        }
        if let image { memoryCache.setObject(image, forKey: key) }
        return image
    }

    static func fetchWebsiteIconIfNeeded(for slice: CustomSlice) {
        guard slice.kind == .website,
              let url = URL(string: slice.payload),
              url.scheme?.lowercased() == "https",
              url.host != nil,
              let iconURL = URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL else { return }
        let file = cacheFile(for: url)
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        Task.detached(priority: .utility) {
            guard let data = await Self.downloadLimited(iconURL, maximumBytes: 512 * 1024),
                  Self.decodeIcon(data) != nil else { return }
            try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    private static func cacheFile(for url: URL) -> URL {
        let site = (url.host ?? "") + (url.port.map { "-\($0)" } ?? "")
        let safe = site.replacingOccurrences(of: "[^A-Za-z0-9.-]", with: "", options: .regularExpression)
        return cacheFolder.appendingPathComponent(safe + ".icon")
    }

    private static func downloadLimited(_ url: URL, maximumBytes: Int) async -> Data? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("Navring/0.1", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request, delegate: SameSiteRedirects())
            if let http = response as? HTTPURLResponse {
                guard (200..<300).contains(http.statusCode) else { return nil }
                if let length = http.value(forHTTPHeaderField: "Content-Length").flatMap(Int.init), length > maximumBytes { return nil }
            }
            var data = Data()
            data.reserveCapacity(min(maximumBytes, 64 * 1024))
            for try await byte in bytes {
                data.append(byte)
                if data.count > maximumBytes { return nil }
            }
            return data.isEmpty ? nil : data
        } catch {
            return nil
        }
    }

    static func decodeIcon(_ data: Data) -> NSImage? {
        if let image = NSImage(data: data) { return image }
        guard data.count > 6, data[0] == 0, data[1] == 0, data[2] == 1, data[3] == 0 else { return nil }
        let count = Int(data[4]) | Int(data[5]) << 8
        var best: (bytes: Int, offset: Int, area: Int)?
        for index in 0..<min(count, 32) {
            let entry = 6 + index * 16
            guard entry + 16 <= data.count else { break }
            let width = data[entry] == 0 ? 256 : Int(data[entry])
            let height = data[entry + 1] == 0 ? 256 : Int(data[entry + 1])
            let byteCount = Int(data[entry + 8]) | Int(data[entry + 9]) << 8 | Int(data[entry + 10]) << 16 | Int(data[entry + 11]) << 24
            let offset = Int(data[entry + 12]) | Int(data[entry + 13]) << 8 | Int(data[entry + 14]) << 16 | Int(data[entry + 15]) << 24
            let area = width * height
            if offset + byteCount <= data.count, area > (best?.area ?? 0) {
                best = (byteCount, offset, area)
            }
        }
        guard let best else { return nil }
        let embedded = data.subdata(in: best.offset..<(best.offset + best.bytes))
        return NSImage(data: embedded)
    }

    private static func resized(_ image: NSImage, side: CGFloat) -> NSImage {
        let result = NSImage(size: NSSize(width: side, height: side))
        result.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)
        result.unlockFocus()
        return result
    }
}

/// The icon comes from the site the person typed, and from nowhere else.
final class SameSiteRedirects: NSObject, URLSessionTaskDelegate {
    static func allows(_ next: URL?, from original: URL?) -> Bool {
        guard let next, let original else { return false }
        return next.scheme?.lowercased() == "https" && next.host?.lowercased() == original.host?.lowercased() && next.port == original.port
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        Self.allows(request.url, from: task.originalRequest?.url) ? request : nil
    }
}
