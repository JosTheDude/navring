import AppKit
import SwiftUI

@MainActor enum Snapshots {
    /// Renders every module's snapshots offscreen. Nothing appears on screen and no module is started.
    static func render(to folder: URL, matching filter: String?) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for snapshot in Registry.modules.flatMap({ $0.snapshots }) where filter.map(snapshot.name.contains) ?? true {
            let host = NSHostingView(rootView: snapshot.view().frame(width: snapshot.size.width, height: snapshot.size.height)
                .background(Color(white: 0.16)).environment(\.colorScheme, .dark))
            host.frame = NSRect(origin: .zero, size: snapshot.size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            // Async images and onAppear state need a few run loop turns to settle.
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            let file = folder.appendingPathComponent(snapshot.name + ".png")
            do { try rep.representation(using: .png, properties: [:])?.write(to: file); print(file.path) }
            catch { fputs("[snapshot] \(snapshot.name): \(error)\n", stderr) }
        }
    }
}
