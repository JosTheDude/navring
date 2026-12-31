import AppKit

@MainActor enum Registry {
    static let modules: [Module.Type] = [
        RingModule.self, ImagesModule.self, PDFModule.self, MediaModule.self, FilesModule.self,
        SystemModule.self, MusicModule.self, KeyboardModule.self, AppModule.self,
    ]

    /// Computed so a custom slice shows up as soon as it is added or edited.
    static var items: [RingItem] { modules.flatMap { $0.items } }

    /// Top-level slices, in order, clockwise from 12 o'clock. Anything a ring can do that is not listed lands in More
    /// (called Utilities in the Quick ring).
    static let defaultLayout: [RingKind: [String]] = [
        .image: ["image.convert", "image.compress", "image.background", "image.crop", "image.annotate", "file.menu", "image.shareSafely"],
        .video: ["video.convert", "video.compress", "video.trim", "video.speed", "video.crop", "video.split", "video.join", "file.menu"],
        .audio: ["audio.convert", "audio.compress", "audio.trim", "audio.speed", "audio.split", "audio.join", "file.menu"],
        .pdf: ["pdf.convert", "pdf.merge", "pdf.split", "pdf.organize", "pdf.sign", "pdf.compress", "file.menu"],
        .file: ["file.convert", "file.uninstall", "file.float", "file.airdrop", "file.upload", "file.moveTo", "file.copyTo", "file.terminal", "file.copyPath"],
        .starter: ["system.clipboard", "system.screenshot", "system.focus", "system.awake", "system.missionControl", "system.darkMode", "system.music"],
    ]

    /// Runs another module's item, e.g. Annotate on a fresh screenshot.
    static func run(_ id: String, urls: [URL]) {
        func find(_ items: [RingItem]) -> RingItem? {
            for item in items { if item.id == id { return item }; if let child = find(item.children) { return child } }
            return nil
        }
        find(items)?.run?(RingContext(urls: urls, ring: .ring(for: urls), point: NSEvent.mouseLocation, frontApp: NSWorkspace.shared.frontmostApplication))
    }
}
