import SH1Assets
import simd

/// The parts of a WORLD_ENV_PRESETS record that SHR draws. Lengths and factors are Q12, colors 8-bit.
struct EnvironmentPreset: Equatable {
    /// Preset 1: the foggy day in the street.
    static let street = EnvironmentPreset(
        light: 4505, tint: [3891, 4096, 4423], fog: [108, 100, 116], distance: 55_296, snow: 48, rain: 14,
        brightness: 0)
    /// Preset 6: the end of the alley. The picture gains the brightness of the options menu.
    static let dark = EnvironmentPreset(
        light: 1802, tint: [1638, 2867, 4096], fog: [0, 0, 0], distance: 57_344, snow: 16, rain: 8, brightness: 4096)
    /// Preset 10: only the lighter is left.
    static let lighter = EnvironmentPreset(
        light: 0, tint: [4096, 3276, 2457], fog: [0, 0, 0], distance: 163_840, snow: 32, rain: 18, brightness: 4096,
        spot: 2048, levelMax: 146, hasFog: false)

    let light: Int
    let tint, fog: SIMD3<Int>
    var distance: Int
    /// MAP0_S00 reads only the red value of the two particle colors.
    let snow, rain: Int
    let brightness: Int
    /// The strength of the light that Harry carries.
    var spot = 0
    /// The brightest level that this light can give, where 128 keeps the color of a texture.
    var levelMax = 255
    var hasFog = true

    /// The dark street of Combat Test. Its fog is black, and ``NightLight`` has the color of the snow.
    init(_ night: LightEnvironment) {
        self.init(
            light: night.world, tint: night.tint, fog: .zero, distance: night.fogDistance, snow: 0, rain: 0,
            brightness: 4096, spot: night.spot, levelMax: night.levelLimit, hasFog: night.hasFog)
    }

    /// The light of a map by day.
    init(_ preset: LightPreset) {
        let light = preset.environment
        self.init(
            light: light.world, tint: light.tint, fog: preset.fog, distance: light.fogDistance, snow: preset.snow.x,
            rain: preset.rain.x, brightness: preset.brightness, spot: light.spot,
            levelMax: light.levelLimit, hasFog: light.hasFog)
    }

    /// The light of a scene in a dark map. The lamp there flickers.
    init(_ night: LightEnvironment, of preset: LightPreset) {
        self.init(preset)
        spot = night.spot
    }

    private init(
        light: Int, tint: SIMD3<Int>, fog: SIMD3<Int>, distance: Int, snow: Int, rain: Int, brightness: Int,
        spot: Int = 0, levelMax: Int = 255, hasFog: Bool = true
    ) {
        self.light = light
        self.tint = tint
        self.fog = fog
        self.distance = distance
        self.snow = snow
        self.rain = rain
        self.brightness = brightness
        self.spot = spot
        self.levelMax = levelMax
        self.hasFog = hasFog
    }

    /// The change from ``dark`` to ``lighter`` by WorldEnv_StateLerp. The fog and the brightest level wait for the
    /// second half.
    static func lighter(weight: Int) -> EnvironmentPreset {
        let late = min(max((weight - 2048) * 2, 0), 4096)
        let fog = dark.blended(with: .lighter, weight: late)
        var preset = dark.blended(with: .lighter, weight: weight)
        preset.distance = fog.distance
        preset.levelMax = fog.levelMax
        preset.hasFog = late < 4096
        return preset
    }

    /// WorldEnv_StateLerp. Every value is a linear average.
    func blended(with other: EnvironmentPreset, weight: Int) -> EnvironmentPreset {
        func mix(_ a: Int, _ b: Int) -> Int { (a * (4096 - weight) + b * weight) >> 12 }
        func mix(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> {
            SIMD3(mix(a.x, b.x), mix(a.y, b.y), mix(a.z, b.z))
        }
        return EnvironmentPreset(
            light: mix(light, other.light), tint: mix(tint, other.tint), fog: mix(fog, other.fog),
            distance: mix(distance, other.distance), snow: mix(snow, other.snow), rain: mix(rain, other.rain),
            brightness: mix(brightness, other.brightness), spot: mix(spot, other.spot),
            levelMax: mix(levelMax, other.levelMax))
    }
}
