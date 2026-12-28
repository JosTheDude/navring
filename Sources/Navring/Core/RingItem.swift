import AppKit
import SwiftUI

struct RingContext {
    var urls: [URL]
    var ring: RingKind
    /// Where the ring opened, in global AppKit coordinates.
    var point: CGPoint
    /// The app that was in front before the ring opened.
    var frontApp: NSRunningApplication?
}

/// One slice. It either runs something or opens a second level of slices.
struct RingItem: Identifiable {
    /// Stable, dotted, module first: "image.convert.jpg". Saved in user layouts, so never rename one.
    let id: String
    let title: String
    /// SF Symbol that exists on macOS 14.
    let symbol: String
    let rings: Set<RingKind>
    var children: [RingItem] = []
    /// Second level built when it opens, e.g. recent folders. Used instead of `children`.
    var dynamicChildren: (@MainActor (RingContext) -> [RingItem])?
    /// For toggles such as Keep Awake: the slice shows as on.
    var isOn: (@MainActor () -> Bool)?
    /// Hides the item for selections it cannot handle, e.g. Merge needs two files.
    var accepts: ([URL]) -> Bool = { _ in true }
    var run: (@MainActor (RingContext) -> Void)?
}

/// What each feature folder contributes to the app.
@MainActor protocol Module {
    static var items: [RingItem] { get }
    static var settings: [SettingsPane] { get }
    static var snapshots: [Snapshot] { get }
    /// Called once at launch and once at quit. `stop` must undo any system state the module changed.
    static func start()
    static func stop()
}

extension Module {
    static var settings: [SettingsPane] { [] }
    static var snapshots: [Snapshot] { [] }
    static func start() {}
    static func stop() {}
}

struct SettingsPane: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let view: @MainActor () -> AnyView
}

/// A view rendered to PNG by `Navring --snapshot <dir>`, so UI can be reviewed without driving the real app.
struct Snapshot {
    let name: String
    let size: CGSize
    let view: @MainActor () -> AnyView
}
