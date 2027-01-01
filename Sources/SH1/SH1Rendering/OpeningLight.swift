import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SHRendering
import simd

/// The light and fog of MAP0_S00 at one moment, ready for the shaders. The transition of func_800DCC54.
struct OpeningLight: Equatable {
    static let street = OpeningLight(darkness: 0)
    /// The share of each linear channel in the brightness of a color.
    static let luminance = SIMD3<Float>(0.2126, 0.7152, 0.0722)

    /// The mean loss of the 4x4 dither when the PS1 truncates a pass to RGB555, and its brightest level.
    private static let ditherLoss: Float = 4
    private static let white: Float = 248
    /// The 8-bit color of a surface by which ``gain`` compares two lights.
    private static let midtone: Float = 0.5

    /// The ``rampOffset`` of a light without fog, which then never grows.
    private static let noFog: Float = -1

    /// The share of ``lift`` that Enhanced loses with the darkness around the lighter, and in the night.
    private static let nightDepth: Float = 0.7
    /// The night of Enhanced in linear light: the haze near the ground, and how much of the day's sky is left overhead.
    private static let nightHaze = SIMD3<Float>(0.0028, 0.0036, 0.0058)
    private static let nightSky = SIMD3<Float>(0.008, 0.011, 0.018)
    /// The same in a dark room, which is black as in the original.
    private static let roomHaze = nightHaze * roomShare, roomSky = nightSky * roomShare
    private static let roomShare: Float = 0.12
    /// The least share of ``tint`` that Enhanced leaves everywhere at night, so that shapes stay visible.
    private static let nightReach: Float = 0.16, roomReach: Float = 0.03

    /// What the texture color is multiplied by. The lamp's levels come on top.
    let tint: SIMD3<Float>
    /// The 8-bit fog color.
    let fog: SIMD3<Float>
    /// How much more slowly than in the street the fog grows with depth, as an offset from 1.
    let rampOffset: Float
    /// What the brightness setting adds to every pixel, in 8-bit levels.
    private(set) var lift: Float
    /// The share of the brightness setting that counts in this light, Q12.
    private let adjustment: Int
    /// The strength of the snow and rain sprites, where 128 keeps their color.
    let snow, rain: Float
    /// Set once the lighter gives light, and in the night of Combat Test.
    var lamp: LighterLamp?
    /// The way of an even light from one side, times its strength from 0 to 1. Nil where there is none.
    private let sunlight: SIMD3<Float>?
    /// The share of ``tint`` that such a light leaves to every surface.
    private let ambient: Float
    /// How far the flashlight is on, from 0 to 1. `nil` outside the night of Combat Test.
    private let flashlight: Float?
    /// Whether the night of ``flashlight`` is in a room.
    private let isIndoors: Bool

    /// - Parameters:
    ///   - darkness: From the street at 0 to the dark alley at 1.
    ///   - lighter: How far the light of the lighter has replaced the darkness, from 0 to 1.
    init(darkness: Float, lighter: Float = 0) {
        func weight(_ share: Float) -> Int { Int((simd_clamp(share, 0, 1) * 4096).rounded()) }
        let isLit = lighter > 0
        let preset =
            isLit
            ? EnvironmentPreset.lighter(weight: weight(lighter))
            : EnvironmentPreset.street.blended(with: .dark, weight: weight(darkness))
        self.init(preset, isLit: isLit, flashlight: nil)
    }

    /// A dark street or room with Harry's flashlight.
    init(night: LightEnvironment, isIndoors: Bool = false) {
        let share = Float(night.spot) / Float(LightEnvironment.on.spot)
        self.init(EnvironmentPreset(night), isLit: true, flashlight: min(share, 1), isIndoors: isIndoors)
    }

    /// The light of a scene in a dark map, with a haze of its own.
    init(night: LightEnvironment, of preset: LightPreset) {
        self.init(EnvironmentPreset(night, of: preset), isLit: true, flashlight: nil)
    }

    /// A map by day.
    ///
    /// - Parameter sunlight: The way of the light where it comes from one side, or zero if none does.
    init(day preset: LightPreset, sunlight: SIMD3<Float>) {
        let way = preset.isDirectional ? sunlight * Float(preset.environment.spot) / 4096 : nil
        self.init(EnvironmentPreset(preset), isLit: false, flashlight: nil, sunlight: way)
    }

    /// - Parameter isLit: Whether Harry carries a light.
    private init(
        _ preset: EnvironmentPreset, isLit: Bool, flashlight: Float?, isIndoors: Bool = false,
        sunlight: SIMD3<Float>? = nil
    ) {
        self.flashlight = flashlight
        self.isIndoors = isIndoors
        self.sunlight = sunlight
        ambient = Float(preset.light) / 4096
        // WorldEnvRender_WorldLightingParamSet shifts each Q12 tint by 5,
        // then the light-mode-none path applies the world intensity.
        // The spot path keeps it apart, as the lowest level of a surface.
        // So does the light from one side.
        let isApart = isLit || sunlight != nil
        func level(_ tint: Int) -> Float { Float(isApart ? tint >> 5 : ((tint >> 5) * preset.light) >> 12) }
        lamp = isLit ? LighterLamp(preset) : nil
        tint = SIMD3(level(preset.tint.x), level(preset.tint.y), level(preset.tint.z)) / 128
        fog = SIMD3(Float(preset.fog.x), Float(preset.fog.y), Float(preset.fog.z))
        let step = OpeningFog.rampStep(distance: preset.distance)
        let usualStep = OpeningFog.rampStep(distance: EnvironmentPreset.street.distance)
        rampOffset = preset.hasFog ? step / usualStep - 1 : Self.noFog
        adjustment = preset.brightness
        lift = Self.lift(GameOptions().screenLift, share: preset.brightness)
        snow = Float(preset.snow)
        rain = Float(preset.rain)
    }

    private static func lift(_ brightness: Int, share: Int) -> Float {
        max(0, Float((brightness * share) >> 12) - ditherLoss)
    }

    /// Takes the brightness of the options, in 8-bit levels.
    mutating func adjust(to brightness: Int) { lift = Self.lift(brightness, share: adjustment) }

    /// How much faster than in the street the fog grows.
    var haste: Float { 1 + rampOffset }

    /// The display color where the fog is full.
    var background: SIMD3<Float> {
        (simd_max(fog - Self.ditherLoss, .zero) + lift) / Self.white
    }

    /// The haze of Enhanced, in linear light.
    var linearBackground: SIMD3<Float> {
        guard flashlight == nil else { return darkHaze }
        return Self.linear((simd_max(fog - Self.ditherLoss, .zero) + enhancedLift) / Self.white)
    }

    /// The lights of Enhanced fall off to black. With all of ``lift``, the haze behind a wall would be brighter than
    /// the wall.
    var enhancedLift: Float {
        guard flashlight == nil else { return lift * (1 - Self.nightDepth) }
        guard let lamp else { return lift }

        let night = max(0, 1 - lamp.base / Float(EnvironmentPreset.dark.light >> 5))
        return lift * (1 - Self.nightDepth * night)
    }

    private var darkHaze: SIMD3<Float> { isIndoors ? Self.roomHaze : Self.nightHaze }

    /// The 8-bit fog color that becomes ``darkHaze`` once the shader has added ``enhancedLift``.
    private var nightFog: SIMD3<Float> {
        Self.encoded(darkHaze) * Self.white + Self.ditherLoss - enhancedLift
    }

    /// For the sky of a mod.
    var dimming: StreetDimming {
        guard self != .street else { return .none }
        return StreetDimming(
            haze: linearBackground / Self.street.linearBackground, surfaces: gain,
            sky: flashlight == nil ? gain : isIndoors ? Self.roomSky : Self.nightSky)
    }

    /// Whether the original draws fog in this light. It has none while the flashlight is on.
    var hasFog: Bool { rampOffset > Self.noFog }
    var backgroundLuminance: Float { simd_dot(linearBackground, Self.luminance) }

    /// For lights and materials of Enhanced: how a midtone surface changes from the street, in linear light.
    var gain: SIMD3<Float> {
        guard self != .street else { return .one }

        return shade(at: flashlight == nil ? reach : max(reach, isIndoors ? Self.roomReach : Self.nightReach))
            / Self.street.shade(at: 1)
    }

    /// The light from one side for Enhanced: its way, and what it adds to ``gain`` where it meets a surface head-on.
    var sideLight: (way: SIMD3<Float>, gain: SIMD3<Float>)? {
        guard let sunlight, sunlight != .zero else { return nil }

        let level = simd_length(sunlight)
        return (sunlight / level, (shade(at: reach + level) - shade(at: reach)) / Self.street.shade(at: 1))
    }

    /// The share of ``tint`` that reaches everything, also without the lamp.
    private var reach: Float { lamp.map { $0.base / 128 } ?? (sunlight == nil ? 1 : ambient) }

    /// A midtone surface that takes this share of ``tint``, in linear light.
    private func shade(at reach: Float) -> SIMD3<Float> {
        Self.linear(Self.midtone * tint * reach + enhancedLift / Self.white)
    }

    /// Sets the light on a material of ``OpeningFog`` or ``LitStreet``.
    /// - Parameter masked: See ``OpeningFog/material(_:image:enabled:actor:masked:)``.
    @MainActor func apply(to material: ShaderMaterial, enhanced: Bool = false, masked: Bool = false) {
        applyFog(to: material, enhanced: enhanced)
        if masked { material.parameters.vector0 = SIMD4(.zero, material.parameters.vector0.w) }
        material.parameters.vector1 = SIMD4(tint, material.parameters.vector1.w)
        material.parameters.vector2 = SIMD4(lamp?.position ?? .zero, reach)
        // The shader tells the two lights apart by the last number.
        material.parameters.vector15 =
            lamp.map { SIMD4($0.direction * $0.intensity, $0.levelMax) } ?? sunlight.map { SIMD4($0, -1) } ?? .zero
    }

    /// Sets only what `opening_fog` and the lift of `opening_linear` read.
    @MainActor func applyFog(to material: ShaderMaterial, enhanced: Bool = false) {
        // The original has no fog in the light of the flashlight. Enhanced keeps that of the day, because its light
        // reaches farther.
        let hasNightFog = enhanced && flashlight != nil
        material.parameters.vector0 = SIMD4(hasNightFog ? nightFog : fog, material.parameters.vector0.w)
        material.parameters.vector3.x = hasNightFog ? 0 : rampOffset
        material.parameters.vector3.y = enhanced ? enhancedLift : lift
    }

    static func linear(_ color: SIMD3<Float>) -> SIMD3<Float> {
        func decode(_ value: Float) -> Float {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return SIMD3(decode(color.x), decode(color.y), decode(color.z))
    }

    private static func encoded(_ light: SIMD3<Float>) -> SIMD3<Float> {
        func encode(_ value: Float) -> Float {
            value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
        }
        return SIMD3(encode(light.x), encode(light.y), encode(light.z))
    }
}
