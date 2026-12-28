import AppKit
import SwiftUI

let app = NSApplication.shared
let args = CommandLine.arguments

if let flag = args.firstIndex(of: "--snapshot"), args.count > flag + 1 {
    app.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        Snapshots.render(to: URL(fileURLWithPath: args[flag + 1]), matching: args.count > flag + 2 ? args[flag + 2] : nil)
    }
    exit(0)
}

let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
