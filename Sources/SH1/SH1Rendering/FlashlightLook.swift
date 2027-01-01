import simd

/// How the lights of ``StreetLights`` share Harry's flashlight.
struct FlashlightLook {
    static let dynamic = Self(beam: 7, spill: 0, glow: 1, glowRange: 5, glowPlace: behindHarry, back: 0, strongest: 1)
    /// Standard materials return less of a light than ``LitStreet``.
    static let street = Self(beam: 13, spill: 0, glow: 2, glowRange: 5, glowPlace: behindHarry, back: 0, strongest: 1)
    /// The lamp of the original fades slowly to the sides, so the walls and the floor beside Harry are bright and
    /// everything behind him is black. In most rooms its strength is little more than half of that in the streets.
    /// The mall has all of it, and there these lights would be brighter than the original.
    static let room = Self(
        beam: 40, spill: 55, glow: 4, glowRange: 3.5, glowPlace: [0.6, -0.1], back: 5, strongest: 0.7)

    /// The camera of the streets sees Harry's back.
    private static let behindHarry = SIMD2<Float>(-1.4, 0.9)

    /// The strength of the narrow beam, the only light with shadows.
    let beam: Float
    /// The strength of the wide, soft light to the front.
    let spill: Float
    /// The strength of what the surroundings return to Harry.
    let glow: Float
    /// In metres.
    let glowRange: Float
    /// In metres from the lamp, along its beam and up.
    let glowPlace: SIMD2<Float>
    /// The strength of a light so small that it only shows Harry's back and leaves the walls behind him black.
    let back: Float
    /// The largest share of all these that a lamp gets, where 1 is the lamp of the streets.
    let strongest: Float
}
