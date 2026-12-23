import AppKit
import SwiftUI
import SH1Assets
import SH1Game
import SHRendering
import SH1Rendering

@main
struct SHRApp: App {
    @State private var session = Session()
    private static let isBundled = Bundle.main.bundleURL.pathExtension == "app"

    init() {
        // The SwiftPM executable runs without an app bundle.
        if !Self.isBundled {
            NSApplication.shared.setActivationPolicy(.regular)
        }
    }

    var body: some SwiftUI.Scene {
        Window("SHR", id: "shr") {
            RootView(session: session)
                .frame(minWidth: 640, minHeight: 360)
                .preferredColorScheme(.dark)
                .onAppear {
                    // WindowServer rejects activation before the first window exists.
                    if !Self.isBundled {
                        DispatchQueue.main.async {
                            NSApp.windows.first(where: { $0.canBecomeMain })?.orderFrontRegardless()
                            NSApp.activate()
                        }
                    }
                    guard session.game == nil, !session.loading, let disc = startupDisc() else { return }
                    let args = CommandLine.arguments
                    session.open(
                        disc, initial: args.contains("--town") ? .town : args.contains("--cafe") ? .cafe : .opening,
                        combat: args.contains("--combat"))
                }
        }
        .defaultSize(width: 1280, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Disc Image…") { session.choose() }.keyboardShortcut("o")
                Button("Save Frame…") { session.export() }.keyboardShortcut("s")
                    .disabled(session.game == nil || session.loading)
            }
            CommandMenu("Game") {
                Button("Restart Scene") { session.game?.reset() }
                    .keyboardShortcut("r")
                    .disabled(session.game == nil || session.loading)
                Button("Combat Test") { session.select(.opening, combat: true) }
                    .keyboardShortcut("b")
                    .disabled(session.game == nil || session.loading || session.game?.combatStatus != nil)
                if let game = session.game, let status = game.combatStatus {
                    Menu("Restart Combat") {
                        Picker("Opponents", selection: game.restartOption(\.opponents, in: status.rules)) {
                            ForEach(CombatOpponents.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Picker("Difficulty", selection: game.restartOption(\.difficulty, in: status.rules)) {
                            Text("Easy").tag(CombatDifficulty.easy)
                            Text("Normal").tag(CombatDifficulty.normal)
                            Text("Hard").tag(CombatDifficulty.hard)
                        }
                        .pickerStyle(.inline)
                        Divider()
                        Picker("Hyper Blaster", selection: game.restartOption(\.blasterColor, in: status.rules)) {
                            Text("Red").tag(BlasterColor.red)
                            Text("Yellow").tag(BlasterColor.yellow)
                            Text("Green").tag(BlasterColor.green)
                        }
                        Toggle("Later Town Speed", isOn: game.restartOption(\.laterTown, in: status.rules))
                        Toggle("Extra Auto Aiming", isOn: game.restartOption(\.extraAutoAiming, in: status.rules))
                    }
                    .disabled(session.loading || !game.controlling)
                    Toggle(
                        "Unlimited Reserve Ammo",
                        isOn: Binding(
                            get: { game.combatStatus?.unlimited ?? true },
                            set: { game.setUnlimitedAmmunition($0) }
                        )
                    )
                    .disabled(session.loading)
                }
                Menu("Location") {
                    ForEach(Location.allCases, id: \.self) { place in
                        Button(place.rawValue) { session.select(place) }
                            .disabled(place == session.game?.map.location && session.game?.combatStatus == nil)
                    }
                }
                .disabled(session.game == nil || session.loading)
                if let game = session.game {
                    Toggle(
                        "Free Camera",
                        isOn: Binding(
                            get: { !game.controlling },
                            set: { game.controlHarry(!$0) })
                    )
                    .disabled(session.loading)
                }
            }
            CommandMenu("Graphics") {
                if let game = session.game {
                    Picker(
                        "Fog",
                        selection: Binding(
                            get: { game.fog },
                            set: { mode in
                                do { try game.setFog(mode) } catch { session.error = error.localizedDescription }
                            })
                    ) {
                        Text(game.lighting == .enhanced ? "Distance" : "Original").tag(FogMode.original)
                        if game.stage.supportsLayeredFog { Text("Layered").tag(FogMode.layered) }
                        Text("Off").tag(FogMode.off)
                    }.pickerStyle(.menu)
                    if game.stage.supportsEnhancedLighting {
                        Picker(
                            "Lighting",
                            selection: Binding(
                                get: { game.lighting },
                                set: { mode in
                                    do { try game.setLighting(mode) } catch {
                                        session.error = error.localizedDescription
                                    }
                                })
                        ) {
                            Text("Original").tag(LightingMode.original)
                            if game.stage.supportsDynamicLighting { Text("Dynamic").tag(LightingMode.dynamic) }
                            Text("Enhanced").tag(LightingMode.enhanced)
                        }.pickerStyle(.menu)
                        Picker("Shadows", selection: Bindable(game).shadows) {
                            Text("Soft").tag(ShadowStyle.soft)
                            Text("Hard").tag(ShadowStyle.hard)
                        }
                        .pickerStyle(.menu)
                        .disabled(game.lighting == .original)
                    }
                    ForEach(game.lighting == .enhanced ? [] : game.stage.surfaceNames, id: \.self) { name in
                        Picker(
                            name,
                            selection: Binding(
                                get: { game.surfaceModes[name] ?? .original },
                                set: { game.setSurfaceMode($0, for: name) })
                        ) {
                            Text("Original").tag(LayeredMaterial.Mode.original)
                            Text("Upscaled").tag(LayeredMaterial.Mode.upscaled)
                            if game.stage.hasWear(name) { Text("Layered").tag(LayeredMaterial.Mode.layered) }
                        }.pickerStyle(.menu)
                    }
                    if game.stage.supportsSurfaceImpacts {
                        Toggle(
                            "Surface Impacts",
                            isOn: Binding(
                                get: { game.surfaceImpacts },
                                set: { enabled in
                                    do { try game.setSurfaceImpacts(enabled) } catch {
                                        session.error = error.localizedDescription
                                    }
                                }))
                    }
                    if game.stage.hasEnhancedTextures {
                        Toggle("Enhanced Textures", isOn: Bindable(game).enhanced)
                    }
                    Menu("Field of View") {
                        Button("Wider") { game.adjustFOV(by: 5) }.disabled(game.fov >= 90)
                        Button("Narrower") { game.adjustFOV(by: -5) }.disabled(game.fov <= 35)
                    }.disabled(game.inCutscene)
                    Divider()
                }
                Toggle("Show FPS", isOn: $session.showFPS)
            }
        }
    }

    static var projectRoots: [URL] {
        // The disc and optional local textures share the same search roots.
        var roots: [URL]
        if isBundled {
            roots = [Bundle.main.bundleURL.deletingLastPathComponent()]
        } else {
            // Xcode's working directory is in DerivedData, outside the package.
            let packageRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            roots = [URL.currentDirectory(), packageRoot]
        }
        // The shared Xcode scheme runs the app from DerivedData.
        if let root = ProcessInfo.processInfo.environment["SHR_PROJECT_ROOT"], root.hasPrefix("/") {
            roots.insert(URL(fileURLWithPath: root, isDirectory: true), at: 0)
        }
        return roots
    }

    private func startupDisc() -> URL? {
        let files = FileManager.default
        if let arg = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("/") }) {
            return files.fileExists(atPath: arg) ? URL(fileURLWithPath: arg) : nil
        }

        // Prefer a local image before probing a saved path in a protected folder.
        // Even a file existence check can prompt on macOS.
        let last = UserDefaults.standard.string(forKey: "lastDisc").map { URL(fileURLWithPath: $0) }
        for root in Self.projectRoots {
            let folder = root.appendingPathComponent("LocalDiscs", isDirectory: true)
            let images =
                (try? files.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil,
                    options: .skipsHiddenFiles)) ?? []
            if let local = Library.localImage(in: images, last: last) { return local }
        }
        guard let last, files.fileExists(atPath: last.path) else { return nil }
        return last
    }
}

private extension LocationSession {
    func restartOption<Value>(_ field: WritableKeyPath<CombatRules, Value>, in settings: CombatRules) -> Binding<Value>
    {
        Binding(
            get: { (self.combatStatus?.rules ?? settings)[keyPath: field] },
            set: { value in
                guard self.controlling, var rules = self.combatStatus?.rules else { return }
                rules[keyPath: field] = value
                self.reset(combatRules: rules)
            })
    }
}
