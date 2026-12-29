import SwiftUI

enum SystemModule: Module {
    static var items: [RingItem] {
        let awakeChildren = AwakeDuration.allCases.map { duration in
            RingItem(
                id: "system.awake." + duration.rawValue,
                title: duration.title,
                symbol: duration == .indefinite ? "infinity" : "timer",
                rings: [.starter],
                isOn: { AwakeController.shared.activeDuration == duration },
                run: { _ in AwakeController.shared.select(duration) }
            )
        } + [
            RingItem(
                id: "system.awake.lidClosed",
                title: "Lid closed",
                symbol: "laptopcomputer",
                rings: [.starter],
                isOn: { AwakeController.shared.lidClosedEnabled },
                run: { _ in AwakeController.shared.toggleLidClosed() }
            ),
        ]

        return [
            RingItem(
                id: "system.clipboard", title: "Clipboard", symbol: "clipboard", rings: [.starter],
                isOn: { ClipboardCenter.shared.isRecording },
                run: { context in ClipboardCenter.shared.openHistory(frontApp: context.frontApp, at: context.point) }
            ),
            RingItem(
                id: "system.screenshot", title: "Screenshot", symbol: "camera.viewfinder", rings: [.starter],
                children: [
                    RingItem(id: "system.screenshot.area", title: "Area", symbol: "rectangle.dashed", rings: [.starter],
                             run: { _ in ScreenshotAction.take(.area) }),
                    RingItem(id: "system.screenshot.window", title: "Window", symbol: "macwindow", rings: [.starter],
                             run: { _ in ScreenshotAction.take(.window) }),
                    RingItem(id: "system.screenshot.screen", title: "Screen", symbol: "display", rings: [.starter],
                             run: { _ in ScreenshotAction.take(.screen) }),
                ],
                run: { _ in ScreenshotAction.take(.area) }
            ),
            RingItem(
                id: "system.focus", title: "Focus", symbol: "eye", rings: [.starter],
                isOn: { FocusManager.shared.isActive },
                run: { _ in FocusManager.shared.toggle() }
            ),
            RingItem(
                id: "system.awake", title: "Keep Awake", symbol: "cup.and.saucer", rings: [.starter],
                children: awakeChildren,
                isOn: { AwakeController.shared.isActive }
            ),
            RingItem(
                id: "system.darkMode", title: "Dark Mode", symbol: "moon.fill", rings: [.starter],
                isOn: { DarkModeAction.isOn() },
                run: { _ in DarkModeAction.toggle() }
            ),
            RingItem(
                id: "system.missionControl", title: "Mission Control", symbol: "rectangle.3.group", rings: [.starter],
                run: { _ in MissionControlAction.open() }
            ),
            RingItem(
                id: "system.lock", title: "Lock", symbol: "lock.fill", rings: [.starter],
                run: { _ in LockAction.lock() }
            ),
            RingItem(
                id: "system.mute", title: "Mute", symbol: "speaker.slash.fill", rings: [.starter],
                isOn: { MuteController.isMuted() },
                run: { _ in MuteController.toggle() }
            ),
            RingItem(
                id: "system.emoji", title: "Emoji", symbol: "face.smiling", rings: [.starter],
                run: { context in EmojiAction.openPalette(frontApp: context.frontApp) }
            ),
            RingItem(
                id: "system.color", title: "Colour", symbol: "eyedropper", rings: [.starter],
                dynamicChildren: { _ in
                    let pick = RingItem(id: "system.color.pick", title: "Pick Colour", symbol: "eyedropper", rings: [.starter],
                                        run: { _ in SystemColorStore.shared.pick() })
                    let recent = SystemColorStore.shared.recentHexes.map { hex in
                        RingItem(id: "system.color.recent." + hex.dropFirst(), title: hex, symbol: "paintpalette", rings: [.starter],
                                 run: { _ in SystemColorStore.shared.copy(hex) })
                    }
                    return [pick] + recent
                },
                run: { _ in SystemColorStore.shared.pick() }
            ),
        ]
    }

    static var settings: [SettingsPane] {
        [
            SettingsPane(id: "system.clipboard.settings", title: "Clipboard", symbol: "clipboard", view: {
                AnyView(ClipboardSettingsView(store: ClipboardCenter.shared.store, applySettings: { ClipboardCenter.shared.applySettings() }))
            }),
            SettingsPane(id: "system.awake.settings", title: "Awake", symbol: "cup.and.saucer", view: {
                AnyView(AwakeSettingsView(controller: .shared))
            }),
        ]
    }

    static var snapshots: [Snapshot] { SystemSnapshots.all }

    static func start() {
        ClipboardCenter.shared.start()
        AwakeController.shared.recoverAfterCrash()
    }

    static func stop() {
        ClipboardCenter.shared.stop()
        FocusManager.shared.stop()
        AwakeController.shared.stopForQuit()
    }
}
