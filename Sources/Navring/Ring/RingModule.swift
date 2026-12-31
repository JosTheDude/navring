import SwiftUI

enum RingModule: Module {
    static var items: [RingItem] {
        [
            RingItem(
                id: "ring.settings",
                title: "Settings",
                symbol: "gear",
                rings: [.starter],
                run: { _ in SettingsWindowController.open() }
            ),
            RingItem(
                id: "ring.pause",
                title: "Pause rings",
                symbol: "pause.circle",
                rings: [.starter],
                isOn: { RingSettings.shared.isPaused },
                run: { _ in
                    if RingSettings.shared.isPaused {
                        RingSettings.shared.resume()
                    } else {
                        RingSettings.shared.pauseForOneHour()
                    }
                }
            ),
        ] + CustomSliceFactory.items()
    }

    static var settings: [SettingsPane] {
        [
            SettingsPane(id: "ring.general", title: "General", symbol: "gear") { AnyView(GeneralSettingsView()) },
            SettingsPane(id: "ring.look", title: "Look", symbol: "circle.hexagonpath") { AnyView(LookSettingsView()) },
            SettingsPane(id: "ring.rings", title: "Rings", symbol: "circle.grid.3x3") { AnyView(RingsSettingsView()) },
        ]
    }

    static var snapshots: [Snapshot] {
        var result: [Snapshot] = []
        for style in RingStyle.allCases {
            for material in RingMaterial.allCases {
                result.append(Snapshot(name: "ring-\(style.rawValue)-\(material.rawValue)", size: CGSize(width: 680, height: 680)) {
                    AnyView(
                        RingOverlayView(
                            state: RingSampleData.state(),
                            style: style,
                            material: material,
                            accent: Color(hex: "#FFB340") ?? .orange,
                            showsLabels: true,
                            presented: true
                        )
                        .scaleEffect(1.42)
                        .frame(width: 680, height: 680)
                    )
                })
            }
        }
        result.append(Snapshot(name: "ring-second-level", size: CGSize(width: 680, height: 680)) {
            AnyView(
                RingOverlayView(
                    state: RingSampleData.secondLevelState(),
                    style: .ring,
                    material: .frosted,
                    accent: Color(hex: "#A9DDF7") ?? .blue,
                    showsLabels: true,
                    presented: true
                )
                .scaleEffect(1.42)
                .frame(width: 680, height: 680)
            )
        })
        for style in RingStyle.allCases {
            result.append(Snapshot(name: "ring-back-\(style.rawValue)", size: CGSize(width: 440, height: 440)) {
                var state = RingSampleData.secondLevelState()
                state.highlightedID = nil
                state.centreTitle = "Convert"
                state.backHighlighted = true
                return AnyView(RingOverlayView(state: state, style: style, material: .frosted, accent: .orange, showsLabels: true, presented: true))
            })
        }
        for style in RingStyle.allCases {
            for (name, state) in [("", RingSampleData.state()), ("-second", RingSampleData.secondLevelState()), ("-paged", RingSampleData.pagedState())] {
                result.append(Snapshot(name: "ring-small-\(style.rawValue)\(name)", size: CGSize(width: 440, height: 440)) {
                    AnyView(RingOverlayView(state: state, style: style, material: .frosted, accent: .orange, showsLabels: false, presented: true, isSmall: true))
                })
            }
        }
        result.append(Snapshot(name: "ring-paged", size: CGSize(width: 680, height: 680)) {
            AnyView(
                RingOverlayView(
                    state: RingSampleData.pagedState(),
                    style: .glass,
                    material: .clear,
                    accent: Color(hex: "#E9D3A8") ?? .yellow,
                    showsLabels: true,
                    presented: true
                )
                .scaleEffect(1.42)
                .frame(width: 680, height: 680)
            )
        })
        result.append(Snapshot(name: "color-editor", size: CGSize(width: 248, height: 236)) {
            AnyView(ColorEditor(selection: .constant(Color(hex: "#7A5CFF") ?? .purple)))
        })
        result.append(Snapshot(name: "job-cards", size: CGSize(width: 348, height: 360)) {
            let working = Toast("Compressing 3 images"), done = Toast("Moved to the Trash"), failed = Toast("Compress")
            working.progress = 0.4
            working.cancel = {}
            done.title = "Moved 2 items to the Trash"; done.state = .done; done.undo = { JobResult(message: "Undone") }
            done.urls = [URL(fileURLWithPath: "/tmp/photo.jpg")]
            failed.title = "That didn't work"; failed.detail = "The file is locked."; failed.state = .failed
            return AnyView(VStack(spacing: 8) { ToastCard(toast: working); ToastCard(toast: done); ToastCard(toast: failed) }.padding(8))
        })
        for pane in ["ring.general", "ring.look", "ring.rings", "files", "music", "clean-keyboard"] {
            result.append(Snapshot(name: "settings-window-\(pane)", size: CGSize(width: 900, height: 600)) {
                AnyView(SettingsRootView(selection: pane).frame(width: 900, height: 600))
            })
        }
        result.append(Snapshot(name: "settings-general", size: CGSize(width: 760, height: 860)) {
            AnyView(GeneralSettingsView().frame(width: 760, height: 860))
        })
        result.append(Snapshot(name: "settings-look", size: CGSize(width: 760, height: 520)) {
            AnyView(LookSettingsView().frame(width: 760, height: 520))
        })
        result.append(Snapshot(name: "settings-rings", size: CGSize(width: 760, height: 520)) {
            AnyView(RingsSettingsView().frame(width: 760, height: 520))
        })
        result.append(Snapshot(name: "settings-custom-slice-editor", size: CGSize(width: 560, height: 430)) {
            AnyView(CustomSliceEditor(slice: nil) { _ in }.frame(width: 560, height: 430))
        })
        for allowed in [false, true] {
            result.append(Snapshot(name: allowed ? "permission-helper-allowed" : "permission-helper", size: CGSize(width: 488, height: 128)) {
                let model = PermissionHelperModel()
                model.allowed = allowed
                return AnyView(PermissionHelperView(model: model, close: {}))
            })
        }
        for (page, name) in ["first-run", "first-run-drag", "first-run-quick", "first-run-permissions", "first-run-done"].enumerated() {
            result.append(Snapshot(name: name, size: FirstRunView.size) {
                AnyView(FirstRunView(page: page, still: true, finish: {}).frame(width: FirstRunView.size.width, height: FirstRunView.size.height))
            })
        }
        return result
    }

    static func start() {
        RingController.shared.start()
        MenuBarController.shared.start()
        FirstRunController.showIfNeeded()
    }

    static func stop() {
        RingController.shared.stop()
    }
}
