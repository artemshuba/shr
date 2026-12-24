import Foundation

/// The light and the weather that a map starts with, as `s_MapOverlayHdr` names them.
package struct MapClimate: Sendable, Equatable {
    /// `WorldEnv_MapPresetSet` picks the records of WORLD_ENV_PRESETS by it.
    package enum Light: Int, Sendable {
        /// Preset 1, or 2 in the maps that the program counts as interiors.
        case day = 1
        /// Presets 6 and 3, or 7 and 4 in interiors, without and with the flashlight.
        case dark
        /// Preset 9.
        case special
    }

    /// `WeatherParticle_SnowInit` reads it.
    package enum Weather: Int, Sendable {
        case none, lightSnow, heavySnow, lightWindySnow, heavyWindySnow, lightRain, heavyRain
    }

    package let light: Light
    package let weather: Weather
}

extension MapClimate {
    private static let lightOffset = 0x1a, weatherOffset = 0x1b

    /// - Parameter overlay: One of the files in ``MapName``. The header starts four bytes into it.
    package init(overlay: Data) throws {
        try overlay.check(Self.lightOffset, 2)
        guard let light = Light(rawValue: overlay.u8(Self.lightOffset)),
            let weather = Weather(rawValue: overlay.u8(Self.weatherOffset))
        else { throw FormatError("Unknown light or weather of a map.") }

        self.init(light: light, weather: weather)
    }
}
