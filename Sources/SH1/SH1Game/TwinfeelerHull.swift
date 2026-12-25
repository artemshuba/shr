import SH1Assets

/// func_800D5904 and func_800D5E30. The volumes of the larva follow its joints. All values are native Q12.
struct TwinfeelerHull: Sendable {
    /// The joint in the middle that the volume follows while the larva sinks into the floor.
    private static let middle = 6
    /// Half the height of the volume around that joint, 0.25 m.
    private static let halfHeight = 1024
    /// 0.5 m and 0.4 m.
    private static let outerRadius = 2048, innerRadius = 1638
    /// The bodies along its length: 0.45 m wide, from 0.3 m over the joint.
    private static let limbRadius = 1843, limbTop = 1228

    /// How far the volume is from the larva's position, X and Z.
    private(set) var offset = SIMD2<Int>.zero
    /// Relative to the larva's position.
    private(set) var top = 0, floor = 0, height = 0, aim = 0
    /// 0.3 m before the first update.
    private(set) var outer = 1228, inner = 0
    private(set) var limbs = [ActorCylinder]()

    /// The slide of the volume after its joint takes fixed steps, so it waits for the PAL poll.
    mutating func fit(_ pose: EnemyPose, at p: SIMD3<Int>, sinks: Bool, bodies: [Int], poll: Bool) {
        let joint = pose.joint(sinks ? Self.middle : TwinfeelerAssets.head) &- p
        aim = joint.y
        top = joint.y - Self.halfHeight
        // The original compares a height over the body with the height of the body itself.
        floor = min(top, p.y)
        height = joint.y + Self.halfHeight
        outer = Self.outerRadius
        inner = Self.innerRadius
        if poll {
            let goal = SIMD2(joint.x, joint.z)
            offset = goal &+ PuppetHull.shorten(offset &- goal)
        }

        limbs = bodies.map { index in
            let point = pose.joint(index), place = CombatSpace.world(point)
            // The heights are those of the world in 16 bits, and the query adds the height of the joint to them again.
            let top = Int(Int16(truncatingIfNeeded: point.y - Self.limbTop))
            return ActorCylinder(
                point: [place.x, place.z],
                bottom: -GroanerMovement.metres(point.y + Int(Int16(truncatingIfNeeded: p.y))),
                top: -GroanerMovement.metres(point.y + top),
                radius: GroanerMovement.metres(Self.limbRadius))
        }
    }

    func body(at p: SIMD3<Int>) -> BodyVolume {
        BodyVolume(
            center: CombatSpace.world(p &+ [offset.x, aim, offset.y]), bottom: -GroanerMovement.metres(p.y + height),
            top: -GroanerMovement.metres(p.y + top), radius: GroanerMovement.metres(inner),
            baseY: -GroanerMovement.metres(p.y))
    }

    /// Everything of the usual priority leaves the larva where it goes, Harry too.
    func cylinder(at p: SIMD3<Int>) -> ActorCylinder {
        let place = CombatSpace.world(p &+ [offset.x, 0, offset.y])
        return ActorCylinder(
            point: [place.x, place.z], bottom: -GroanerMovement.metres(p.y + floor),
            top: -GroanerMovement.metres(p.y + top), radius: GroanerMovement.metres(outer), inner: body(at: p),
            priority: .high)
    }
}
