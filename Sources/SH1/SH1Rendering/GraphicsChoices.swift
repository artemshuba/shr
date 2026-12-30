import SHRendering

/// What the player has chosen about the graphics, for every location. Each of them takes from it what it has.
package struct GraphicsChoices: Codable, Equatable, Sendable {
    /// Nil until the player chooses one. A location then has its own defaults.
    package private(set) var preset: GraphicsPreset?
    /// What differs from the preset, if anything.
    package var fog: FogMode?
    package var lighting: LightingMode?
    package var shadows: ShadowStyle?
    /// By the name of a surface. An empty text stands for the original.
    private var surfaces = [String: String]()
    /// By ``ModSwitch/id``.
    private var mods = [String: Bool]()

    /// Chooses everything at once.
    package init(_ preset: GraphicsPreset? = nil) { self.preset = preset }

    /// Whether anything differs from the preset.
    package var isCustom: Bool { self != Self(preset) }

    package subscript(surface name: String) -> String? {
        get { surfaces[name] }
        set { surfaces[name] = newValue }
    }

    package subscript(mod id: String) -> Bool? {
        get { mods[id] }
        set { mods[id] = newValue }
    }
}

extension Stage {
    /// What the choices of the player come to in the current location.
    package func settings(for choices: GraphicsChoices) -> GraphicsSettings {
        var settings = settings(for: choices.preset ?? .original)
        if let fog = choices.fog, hasFog, fog != .layered || supportsLayeredFog { settings.fog = fog }
        if supportsEnhancedLighting {
            if let lighting = choices.lighting, lighting != .dynamic || supportsDynamicLighting {
                settings.lighting = lighting
            }
            if let shadows = choices.shadows { settings.shadows = shadows }
        }

        for id in modIDs { choices[mod: id].map { settings[mod: id] = $0 } }
        for name in surfaceNames {
            // The switch of a mod is stronger than the look of one of its surfaces, which is kept for later.
            if let mod = mod(ofSurface: name) {
                settings[surface: name] = settings[mod: mod] ? presetLook(of: name) : nil
                guard settings[mod: mod] else { continue }
            }
            guard let look = choices[surface: name] else { continue }

            settings[surface: name] = looks(of: name).contains(look) ? look : nil
        }
        return settings
    }
}
