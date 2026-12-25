/// A row of WORLD_ENV_PRESETS: the light, the fog and the colors of what falls from the sky. Fractions are Q12.
package struct LightPreset: Sendable, Equatable {
    /// The light of a map in the streets by day, and in the rooms.
    package static let day = 1, dayIndoors = 2
    /// The light that fits a dark place: without and with the flashlight, in the streets and in the rooms.
    package static let dark = SIMD2(6, 3), darkIndoors = SIMD2(7, 4)
    package static let special = 9

    package let environment: LightEnvironment
    /// `WorldEnvFlag_FlashlightAllowed`
    package let allowsFlashlight: Bool
    /// How much of the brightness of the options counts, Q12: all of it with `WorldEnvFlag_EnableBrightness`.
    package let brightness: Int
    /// Whether Harry's flashlight or a lamp of the map gives the light.
    package var hasLamp: Bool { !isDirectional && environment.spot > 0 }
    /// Whether the light comes from one side of the world, and evenly. See ``CameraZone/Sun``.
    package let isDirectional: Bool
    /// 8-bit colors.
    package let fog, snow, rain: SIMD3<Int>
}

extension LightPreset {
    private enum Flag { static let dark = 1, flashlight = 2, brightness = 4, flare = 16 }

    /// Byte offsets in a row.
    private enum Row {
        static let size = 44
        static let flags = 0, levelLimit = 1, mode = 2, spot = 4, world = 6, tint = 8
        static let fogMode = 14, fogDistance = 16, fog = 20, snow = 33, rain = 37
        /// The mode of ``isDirectional``.
        static let directional = 2
    }

    private static let table = 0x800a_8fa8
    private static let count = 20
    private static let fullFlare = 4096, fullBrightness = 4096

    init(_ number: Int, in program: GameProgram) throws {
        guard (0..<Self.count).contains(number) else { throw FormatError("Unknown light \(number).") }

        let row = program.offset(of: Self.table) + number * Row.size, data = program.data
        try data.check(row, Row.size)
        func color(_ offset: Int) -> SIMD3<Int> {
            SIMD3(data.u8(row + offset), data.u8(row + offset + 1), data.u8(row + offset + 2))
        }

        let flags = data.u8(row + Row.flags)
        environment = LightEnvironment(
            isDark: flags & Flag.dark != 0, spot: data.i16(row + Row.spot), world: data.i16(row + Row.world),
            tint: SIMD3(
                data.i16(row + Row.tint), data.i16(row + Row.tint + 2), data.i16(row + Row.tint + 4)),
            levelLimit: data.u8(row + Row.levelLimit), hasFog: data.u8(row + Row.fogMode) != 0,
            fogDistance: data.i32(row + Row.fogDistance), flare: flags & Flag.flare == 0 ? 0 : Self.fullFlare)
        allowsFlashlight = flags & Flag.flashlight != 0
        brightness = flags & Flag.brightness == 0 ? 0 : Self.fullBrightness
        isDirectional = data.u8(row + Row.mode) == Row.directional
        fog = color(Row.fog)
        snow = color(Row.snow)
        rain = color(Row.rain)
    }
}
