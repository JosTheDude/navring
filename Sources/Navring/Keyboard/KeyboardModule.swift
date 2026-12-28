import SwiftUI

enum KeyboardModule: Module {
    static var items: [RingItem] {
        [
            RingItem(
                id: "system.cleanKeyboard",
                title: "Clean keyboard",
                symbol: "keyboard",
                rings: [.starter],
                isOn: { CleanKeyboardController.shared.isLocked },
                run: { _ in CleanKeyboardController.shared.toggle() }
            ),
        ]
    }

    static var settings: [SettingsPane] {
        [
            SettingsPane(id: "clean-keyboard", title: "Clean keyboard", symbol: "keyboard") {
                AnyView(KeyboardSettingsView())
            },
        ]
    }

    static var snapshots: [Snapshot] {
        [
            Snapshot(name: "keyboard-overlay", size: CGSize(width: 600, height: 410)) {
                AnyView(
                    CleanKeyboardOverlayView(
                        remaining: 74,
                        lockPointer: true,
                        secureInputWarning: false,
                        unlock: {}
                    )
                    .padding(24)
                )
            },
            Snapshot(name: "keyboard-overlay-warning", size: CGSize(width: 600, height: 445)) {
                AnyView(
                    CleanKeyboardOverlayView(
                        remaining: 31,
                        lockPointer: false,
                        secureInputWarning: true,
                        unlock: {}
                    )
                    .padding(24)
                )
            },
            Snapshot(name: "keyboard-permission", size: CGSize(width: 440, height: 252)) {
                AnyView(KeyboardPermissionView(openSettings: {}).padding(10))
            },
            Snapshot(name: "keyboard-settings", size: CGSize(width: 520, height: 380)) {
                AnyView(KeyboardSettingsView())
            },
        ]
    }

    static func stop() {
        CleanKeyboardController.shared.stopForModuleStop()
    }
}
