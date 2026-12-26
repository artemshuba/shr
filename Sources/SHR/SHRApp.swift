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
                    guard session.game == nil, session.title == nil, !session.loading, let disc = startupDisc()
                    else { return }

                    let start = StartArguments(CommandLine.arguments)
                    session.open(
                        disc, initial: start.location, combat: start.isCombat,
                        rules: start.opponents.map { CombatRules(opponents: $0) })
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
                Toggle("Pause", isOn: $session.paused)
                    .disabled(!session.canPause)
                Button("Saved Games…") { session.openSavedGames() }
                    .keyboardShortcut("l")
                    .disabled(session.loading || session.game?.canOpenSavedGames != true)
                Button("Title Screen") { session.openTitle() }
                    .keyboardShortcut("t")
                    .disabled(session.game == nil || session.loading)
                Button("Restart Scene") { session.restart() }
                    .keyboardShortcut("r")
                    .disabled(session.game == nil || session.loading)
                Button("Combat Test") { session.select(.opening, combat: true) }
                    .keyboardShortcut("b")
                    .disabled(!session.isReady || session.game?.combatStatus != nil)
                if let game = session.game, let status = game.combatStatus {
                    Menu("Restart Combat") {
                        Picker("Opponents", selection: restartOption(\.opponents, in: status.rules)) {
                            ForEach(CombatOpponents.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Picker("Difficulty", selection: restartOption(\.difficulty, in: status.rules)) {
                            Text("Easy").tag(CombatDifficulty.easy)
                            Text("Normal").tag(CombatDifficulty.normal)
                            Text("Hard").tag(CombatDifficulty.hard)
                        }
                        .pickerStyle(.inline)
                        if game.stage.supportsNight {
                            Picker("Time", selection: restartOption(\.time, in: status.rules)) {
                                Text("Day").tag(TimeOfDay.day)
                                Text("Night").tag(TimeOfDay.night)
                            }
                            .pickerStyle(.inline)
                        }
                        Divider()
                        Picker("Hyper Blaster", selection: restartOption(\.blasterColor, in: status.rules)) {
                            Text("Red").tag(BlasterColor.red)
                            Text("Yellow").tag(BlasterColor.yellow)
                            Text("Green").tag(BlasterColor.green)
                        }
                        Toggle("Later Town Speed", isOn: restartOption(\.laterTown, in: status.rules))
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
                Picker("Movement", selection: $session.movement) {
                    Text("Original").tag(MovementStyle.original)
                    Text("Relative to Camera").tag(MovementStyle.cameraRelative)
                }
                .pickerStyle(.menu)
                Picker("Camera Look", selection: $session.lookStyle) {
                    Text("Original").tag(LookStyle.original)
                    Text("Limited").tag(LookStyle.limited)
                    Text("Free").tag(LookStyle.free)
                }
                .pickerStyle(.menu)
                Picker("Controller Layout", selection: $session.padLayout) {
                    Text("Original").tag(PadLayout.original)
                    Text("Modern").tag(PadLayout.modern)
                }
                .pickerStyle(.menu)
                Menu("Location") {
                    ForEach(Location.places, id: \.self) { button(to: $0) }
                    Divider()
                    ForEach(Location.chapters, id: \.first) { chapter in
                        Menu("Chapter \(chapter[0].chapter)") {
                            ForEach(chapter, id: \.self) { button(to: $0) }
                        }
                    }
                }
                .disabled(!session.isReady)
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
                    Group {
                        if game.hasPresets {
                            Toggle("Original", isOn: presetBinding(.original, in: game)).keyboardShortcut("1")
                            Toggle("Enhanced", isOn: presetBinding(.enhanced, in: game)).keyboardShortcut("2")
                            Divider()
                        }
                        if game.stage.hasFog {
                            Picker("Fog", selection: graphicsBinding(\.fog, \.fog, in: game)) {
                                Text(game.graphics.lighting == .enhanced ? "Distance" : "Original").tag(
                                    FogMode.original)
                                if game.stage.supportsLayeredFog { Text("Layered").tag(FogMode.layered) }
                                Text("Off").tag(FogMode.off)
                            }.pickerStyle(.menu)
                        }
                        if game.stage.supportsEnhancedLighting {
                            Picker("Lighting", selection: graphicsBinding(\.lighting, \.lighting, in: game)) {
                                Text("Original").tag(LightingMode.original)
                                if game.stage.supportsDynamicLighting { Text("Dynamic").tag(LightingMode.dynamic) }
                                Text("Enhanced").tag(LightingMode.enhanced)
                            }.pickerStyle(.menu)
                            Picker("Shadows", selection: graphicsBinding(\.shadows, \.shadows, in: game)) {
                                Text("Soft").tag(ShadowStyle.soft)
                                Text("Hard").tag(ShadowStyle.hard)
                            }
                            .pickerStyle(.menu)
                            .disabled(game.graphics.lighting == .original)
                        }
                        ForEach(game.stage.surfaceNames, id: \.self) { name in
                            Picker(name, selection: surfaceBinding(name, in: game)) {
                                Text("Original").tag(String?.none)
                                ForEach(looks(of: name, in: game), id: \.self) { Text($0).tag(Optional($0)) }
                            }.pickerStyle(.menu)
                        }
                        ForEach(game.stage.modTitles, id: \.self) { title in
                            Toggle(title, isOn: modBinding(title, in: game))
                                .disabled(
                                    game.stage.modNeedsEnhancedLighting(title) && game.graphics.lighting != .enhanced)
                        }
                    }
                    Menu("Field of View") {
                        Button("Wider") { session.changeView(by: 1) }.disabled(game.fov >= 90)
                        Button("Narrower") { session.changeView(by: -1) }.disabled(game.fov <= 35)
                    }.disabled(game.inCutscene)
                    Divider()
                }
                Toggle("Show FPS", isOn: $session.showFPS)
            }
            CommandMenu("Sound") {
                Toggle("Original", isOn: soundBinding(.original))
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Toggle("Enhanced", isOn: soundBinding(.enhanced))
                    .keyboardShortcut("2", modifiers: [.command, .option])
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

    private func button(to place: Location) -> some View {
        Button(place.title) { session.select(place) }
            .disabled(place == session.game?.map.location && session.game?.combatStatus == nil)
    }

    /// Leaves out what the current lighting cannot show, unless it is already chosen.
    private func looks(of surface: String, in game: LocationSession) -> [String] {
        let stage = game.stage, graphics = game.graphics
        return stage.looks(of: surface).filter {
            graphics.lighting == .enhanced || graphics[surface: surface] == $0
                || !stage.lookNeedsEnhancedLighting($0, of: surface)
        }
    }

    private func restartOption<Value>(
        _ field: WritableKeyPath<CombatRules, Value>, in settings: CombatRules
    ) -> Binding<Value> {
        Binding(
            get: { (session.game?.combatStatus?.rules ?? settings)[keyPath: field] },
            set: { value in
                guard var rules = session.game?.combatStatus?.rules else { return }

                rules[keyPath: field] = value
                session.restartCombat(rules)
            })
    }

    private func graphicsBinding<Value: Equatable>(
        _ option: WritableKeyPath<GraphicsChoices, Value?>, _ setting: KeyPath<GraphicsSettings, Value>,
        in game: LocationSession
    ) -> Binding<Value> {
        Binding(get: { game.graphics[keyPath: setting] }, set: { session.choose(option, setting, $0) })
    }

    private func surfaceBinding(_ name: String, in game: LocationSession) -> Binding<String?> {
        Binding(get: { game.graphics[surface: name] }, set: { session.graphics[surface: name] = $0 ?? "" })
    }

    private func modBinding(_ title: String, in game: LocationSession) -> Binding<Bool> {
        Binding(get: { game.graphics[mod: title] }, set: { session.setMod(title, isOn: $0) })
    }

    /// Checked while every option matches the preset. Choosing a checked preset changes nothing.
    private func presetBinding(_ preset: GraphicsPreset, in game: LocationSession) -> Binding<Bool> {
        Binding(get: { game.preset == preset }, set: { _ in session.graphics = GraphicsChoices(preset) })
    }

    /// Choosing the checked style changes nothing.
    private func soundBinding(_ style: SoundStyle) -> Binding<Bool> {
        Binding(get: { session.soundStyle == style }, set: { _ in session.soundStyle = style })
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
