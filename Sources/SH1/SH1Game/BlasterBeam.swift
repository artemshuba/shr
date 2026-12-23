import SH1Assets

/// Particle_HyperBlasterBeamDraw, regular map overlays. The sight starts
/// at the current muzzle. The damage trace starts at the prior hand.
package struct BlasterBeam: Sendable {
    package let color: BlasterColor
    package let count: Int
    let contact: CombatRay.Object?
    let origin, vector, end, player: ParticlePoint

    init(
        muzzle: SIMD3<Float>, player: SIMD3<Float>, yaw: Int, pitch: Int, color: BlasterColor,
        trace: CombatTrace
    ) {
        self.color = color
        self.player = ParticlePoint(particle: player)
        origin = CombatRay.position(muzzle) &<< 4
        // Multiply by range before yaw. A unit direction multiplied
        // afterwards loses up to fourteen units on either lateral axis.
        let range = GunAttack.blaster.range
        let horizontal = range * CombatAngles.sine(pitch)
        vector = [
            (horizontal * CombatAngles.sine(yaw)) >> 12,
            range * CombatAngles.sine(pitch + 1024),
            (horizontal * CombatAngles.sine(yaw + 1024)) >> 12,
        ]
        let hit = trace.contact(from: origin.rendered, along: vector.rendered)
        contact = hit?.object
        count = hit.map { min(16, 1 + ($0.distance >> 8)) } ?? 16
        end = hit.map { ParticlePoint(particle: $0.point) } ?? (origin &+ vector)
    }

    /// The callback draws sixteenths of the full ray, except for the
    /// terminal point. Both coordinate translations are truncated to Q8.
    package func point(_ index: Int) -> SIMD3<Float> {
        let p = index == count ? end : origin &+ ((vector &* index) &>> 4)
        return p.beamPoint(relativeTo: player)
    }
}

private extension ParticlePoint {
    func beamPoint(relativeTo player: ParticlePoint) -> SIMD3<Float> {
        let relative = (self &- player) &>> 4
        return (((player &>> 4) &+ relative) &<< 4).rendered
    }
}

package struct StarterCord: Sendable, Equatable {
    package let right, left: SIMD3<Float>

    init(right: SIMD3<Float>, left: SIMD3<Float>, player: SIMD3<Float>) {
        let origin = ParticlePoint(particle: player)
        self.right = ParticlePoint(particle: right).beamPoint(relativeTo: origin)
        self.left = ParticlePoint(particle: left).beamPoint(relativeTo: origin)
    }

    // The drill really does read the lower key for one end of its gate.
    static func visible(attack: Int, lower: Int, upper: Int) -> Bool {
        (attack == 5 && (572..<584).contains(upper)) || (attack == 2 && lower >= 577 && upper < 583)
    }
}
