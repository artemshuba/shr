import SH1Assets
import SH1Game
import simd

/// The flame of one shot: tongues along the barrel and a ragged star around the muzzle.
struct MuzzleFlame {
    /// The flame of a weapon. Lengths are in metres.
    private struct Style {
        let jets: Int
        let length, width: Float
        /// How far the jets lean from the barrel, as a share of their length.
        let spread: Float
        let burst: Float
    }

    /// The light that the flash throws on the smoke, in linear light at the muzzle.
    static let lightColor = SIMD3<Float>(2, 1.15, 0.45)
    /// Metres in which that light falls to half.
    static let lightReach: Float = 0.4
    /// The radius of the glow in the air, relative to the burst.
    private static let glow: Float = 4

    let serial: Int
    let way: SIMD3<Float>
    private let weapon: Weapon

    init?(_ discharge: Discharges.Discharge) {
        guard case .shot(let way) = discharge.kind else { return nil }

        serial = discharge.serial
        self.way = way
        weapon = discharge.weapon
    }

    /// - Parameters:
    ///   - muzzle: In the renderer's space.
    ///   - brightness: Falls from 1 to 0 while the game shows the flash.
    ///   - view: In the renderer's space.
    func quads(at muzzle: SIMD3<Float>, brightness: Float, view: ParticleQuad.View) -> [ParticleQuad] {
        var random = ParticleRandom(seed: serial)
        let style = style, age = 1 - brightness
        func color() -> SIMD3<Float> { [random.next(0...1), age, 0] }

        let glow = style.burst * Self.glow, heart = muzzle + way * style.length * 0.3
        var quads = [
            ParticleQuad(
                facing: view, at: heart, radius: glow, color: color(), strength: brightness,
                look: GunfireShader.Look.glow)
        ]
        for index in 0..<style.jets {
            let lean = SIMD3(random.next(-1...1), random.next(-1...1), random.next(-1...1)) * style.spread
            let long = style.length * random.next(0.75...1.2) * (index == 0 ? 1 : 0.8)
            quads.append(
                ParticleQuad(
                    from: muzzle, along: (way + lean) * long, halfWidth: style.width * random.next(0.8...1.2),
                    view: view, color: color(), strength: brightness, look: GunfireShader.Look.jet))
        }
        quads.append(
            ParticleQuad(
                facing: view, at: muzzle + way * style.burst * 0.2, radius: style.burst * random.next(0.85...1.15),
                color: color(), strength: brightness, look: GunfireShader.Look.burst))
        return quads
    }

    private var style: Style {
        switch weapon {
        case .shotgun: Style(jets: 4, length: 0.42, width: 0.1, spread: 0.3, burst: 0.2)
        case .rifle: Style(jets: 2, length: 0.55, width: 0.065, spread: 0.06, burst: 0.13)
        default: Style(jets: 2, length: 0.3, width: 0.06, spread: 0.12, burst: 0.12)
        }
    }
}
