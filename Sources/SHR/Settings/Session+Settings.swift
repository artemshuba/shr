import Mods
import SH1Game
import SH1Rendering
import SHRendering

/// The settings that the original does not have.
extension Session {
    /// The entry that sets all graphics at once.
    static let presetSetting = "preset"

    /// Follows the summary of a mod that is out of reach.
    private static let lightingNote = "Needs Enhanced lighting."
    /// Take the place of the summary.
    private static let missingPackNote = "Needs its texture pack. Install it below."
    private static let unsupportedPackNote = "The pack is for another version of SHR."
    private static let narrowestView = 35, widestView = 90, viewStep = 5

    /// The pages with their values as they are now.
    var settingsPages: [HostPage] {
        [
            HostPage(id: .rebuild, title: "REBUILD Options", settings: rebuildSettings),
            HostPage(id: .mods, title: "Mods", settings: modSettings),
            HostPage(id: .graphics, title: "Graphics", isListed: false, settings: graphicsSettings),
        ] + (isDeveloper ? developerPages : [])
    }

    func perform(_ request: SettingsRequest) {
        let (id, choice) =
            switch request {
            case .choose(let id, let choice): (id, choice)
            case .perform(let id): (id, 0)
            }
        // Found before the change, which can take it away.
        let setting = hostSetting(id)
        recall(id)
        setting?.change(choice)
        showSettings()
    }

    /// One of the pages or of ``originalSettings``.
    func hostSetting(_ id: SettingsPage.Entry.ID) -> HostSetting? {
        (settingsPages.flatMap(\.settings) + originalSettings).first { $0.entry.id == id }
    }

    // MARK: - REBUILD Options

    private var rebuildSettings: [HostSetting] {
        [
            preset,
            .link("Graphics Details", to: .graphics),
            .choice(
                "sound", "Sound Field", ["Original": .original, "Enhanced": .enhanced], current: soundStyle
            ) { [weak self] in self?.soundStyle = $0 },
            .choice(
                "movement", "Movement", ["Original": .original, "By Camera": .cameraRelative], current: movement
            ) { [weak self] in self?.movement = $0 },
            .choice(
                "look", "Camera Look", ["Original": .original, "Limited": .limited, "Free": .free], current: lookStyle
            ) { [weak self] in self?.lookStyle = $0 },
            .choice("pad", "Pad Layout", ["Original": .original, "Modern": .modern], current: padLayout) {
                [weak self] in self?.padLayout = $0
            },
            fieldOfViewSetting,
            .toggle("logos", "Quick Logo Skip", isOn: skipsLogosAtOnce) { [weak self] in self?.skipsLogosAtOnce = $0 },
            .toggle("fps", "Show FPS", isOn: showFPS) { [weak self] in self?.showFPS = $0 },
            .action("disc", "Open Disc Image") { [weak self] in
                // The panel must not hold the update that asks for it.
                Task { self?.choose() }
            },
        ] + (game == nil ? [] : gameSettings) + (isDeveloper ? [.link("Developer", to: .developer)] : [])
    }

    /// Ways out of a location, which only the buttons of a controller have in the original.
    private var gameSettings: [HostSetting] {
        [
            .action("load", "Load Game", isEnabled: game?.world.canOpenSavedGames == true) {
                [weak self] in self?.openSavedGames()
            },
            .action("title", "Main Menu") { [weak self] in self?.openTitle() },
        ]
    }

    /// "Custom" shows only while something differs from the presets.
    private var preset: HostSetting {
        let presets: [(String, GraphicsPreset)] = [("Original", .original), ("Enhanced", .enhanced)]
        let current = graphics.preset ?? .original
        let isCustom = graphics.isCustom
        let words = presets.map(\.0) + (isCustom ? ["Custom"] : [])
        let selected = isCustom ? presets.count : presets.firstIndex { $0.1 == current } ?? 0
        return HostSetting(SettingsPage.Entry(Self.presetSetting, "Graphics", .choice(words, selected: selected))) {
            [weak self] choice in
            if presets.indices.contains(choice) { self?.choose(presets[choice].1) }
        }
    }

    /// Choosing the current preset takes back what differs from it.
    func choose(_ preset: GraphicsPreset) {
        graphics = GraphicsChoices(preset)
        showSettings()
    }

    private var fieldOfViewSetting: HostSetting {
        let angles = Array(stride(from: Self.narrowestView, through: Self.widestView, by: Self.viewStep))
        let selected = fieldOfView.flatMap { angles.firstIndex(of: Int($0)) }.map { $0 + 1 } ?? 0
        return HostSetting(
            SettingsPage.Entry(
                "view", "Field of View", .choice(["Original"] + angles.map(String.init), selected: selected))
        ) { [weak self] choice in
            self?.fieldOfView = angles.indices.contains(choice - 1) ? Float(angles[choice - 1]) : nil
        }
    }

    // MARK: - Graphics

    /// Without a location, everything that some of them have.
    private var graphicsSettings: [HostSetting] {
        let stage = game?.stage, shown = shownGraphics
        var settings = [HostSetting]()
        if stage?.hasFog != false {
            var fogs: KeyValuePairs<String, FogMode> = ["Original": .original, "Layered": .layered, "Off": .off]
            if stage?.supportsLayeredFog == false { fogs = ["Original": .original, "Off": .off] }
            settings.append(
                .choice("fog", "Fog", fogs, current: shown.fog) { [weak self] in self?.choose(\.fog, \.fog, $0) })
        }
        if stage?.supportsEnhancedLighting != false {
            var modes: KeyValuePairs<String, LightingMode> = [
                "Original": .original, "Dynamic": .dynamic, "Enhanced": .enhanced,
            ]
            if stage?.supportsDynamicLighting == false { modes = ["Original": .original, "Enhanced": .enhanced] }
            settings += [
                .choice("lighting", "Lighting", modes, current: shown.lighting) { [weak self] in
                    self?.choose(\.lighting, \.lighting, $0)
                },
                .choice(
                    "shadows", "Shadows", ["Soft": .soft, "Hard": .hard], current: shown.shadows,
                    isEnabled: shown.lighting != .original
                ) { [weak self] in self?.choose(\.shadows, \.shadows, $0) },
            ]
        }
        if let stage {
            // One that just follows the switch of its mod has nothing to choose.
            let names = stage.surfaceNames.filter { stage.mod(ofSurface: $0) == nil || stage.looks(of: $0).count > 1 }
            settings += names.map { surface($0, of: stage, shown: shown) }
        }
        return settings
    }

    private func surface(_ name: String, of stage: Stage, shown: GraphicsSettings) -> HostSetting {
        // What the lighting cannot show stays away, unless it is chosen.
        let looks = stage.looks(of: name).filter {
            shown.lighting == .enhanced || shown[surface: name] == $0 || !stage.lookNeedsEnhancedLighting($0, of: name)
        }
        let mod = stage.mod(ofSurface: name)
        let selected = shown[surface: name].flatMap(looks.firstIndex).map { $0 + 1 } ?? 0
        return HostSetting(
            SettingsPage.Entry("surface \(name)", name, .choice(["Original"] + looks, selected: selected))
        ) { [weak self] choice in
            // A new look is part of a mod, which has to be on.
            if let mod, choice > 0 { self?.setMod(mod, isOn: true) }
            self?.graphics[surface: name] = looks.indices.contains(choice - 1) ? looks[choice - 1] : ""
        }
    }

    /// What the choices come to here, or in a location that has everything.
    private var shownGraphics: GraphicsSettings {
        game?.graphics ?? Self.settings(for: graphics)
    }

    private static func settings(for choices: GraphicsChoices) -> GraphicsSettings {
        let isEnhanced = choices.preset == .enhanced
        var settings = GraphicsSettings()
        settings.fog = choices.fog ?? (isEnhanced ? .layered : .original)
        settings.lighting = choices.lighting ?? (isEnhanced ? .enhanced : .original)
        settings.shadows = choices.shadows ?? .soft
        return settings
    }

    /// Keeps a choice only if it differs from what the preset does here.
    func choose<Value: Equatable>(
        _ option: WritableKeyPath<GraphicsChoices, Value?>, _ setting: KeyPath<GraphicsSettings, Value>, _ value: Value
    ) {
        let preset = GraphicsChoices(graphics.preset)
        let usual = game?.stage.settings(for: preset) ?? Self.settings(for: preset)
        graphics[keyPath: option] = usual[keyPath: setting] == value ? nil : value
    }

    // MARK: - Mods

    /// The look of the loading screen with the mods that are on.
    var runStyle: RunStyle {
        EnabledMods.loading.filter { isOn($0.menuSwitch) }.reduce(into: RunStyle()) { $1.change(&$0) }
    }

    private var modSettings: [HostSetting] {
        EnabledMods.switches.map(setting) + (canInstallTexturePack ? [texturePackSetting] : [])
    }

    private var texturePackSetting: HostSetting {
        let note =
            if let version = texturePack.pack?.version {
                "Installed: HD Textures \(version). Choose a zip to update."
            } else {
                "Choose the zip of HD Textures or its folder."
            }
        return .action("texture pack", "Install Texture Pack", note: note) { [weak self] in
            // The panel must not hold the update that asks for it.
            Task { self?.chooseTexturePack() }
        }
    }

    private func setting(for mod: ModSwitch) -> HostSetting {
        let hasLight =
            shownGraphics.lighting == .enhanced
            || game?.stage.supportsEnhancedLighting == false && Self.settings(for: graphics).lighting == .enhanced
        let isLit = !mod.needsEnhancedLighting || hasLight, isEnabled = isLit && hasPictures(for: mod)
        let note =
            switch texturePack {
            case .missing where mod.needsPictures: Self.missingPackNote
            case .unsupported where mod.needsPictures: Self.unsupportedPackNote
            default: isLit ? mod.summary : "\(mod.summary) \(Self.lightingNote)"
            }
        return .toggle("mod \(mod.id)", mod.title, isOn: isOn(mod), isEnabled: isEnabled, note: note) {
            [weak self] in self?.setMod(mod.id, isOn: $0)
        }
    }

    /// Whether a mod is on wherever it has something to do.
    private func isOn(_ mod: ModSwitch) -> Bool {
        hasPictures(for: mod) && graphics[mod: mod.id] ?? hasModsOn
    }

    private func hasPictures(for mod: ModSwitch) -> Bool { !mod.needsPictures || texturePack.pack != nil }

    /// What the preset does with the mods.
    private var hasModsOn: Bool { graphics.preset == .enhanced }

    func setMod(_ id: String, isOn: Bool) {
        graphics[mod: id] = hasModsOn == isOn ? nil : isOn
    }
}
