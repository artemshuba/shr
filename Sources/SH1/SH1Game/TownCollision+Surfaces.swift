import SH1Assets

extension TownCollision {
    /// `e_CollisionTriggerFlag`
    enum Surfaces {
        static let map = 1, objects = 1 << 1, block = 1 << 2
    }

    /// Where a way is open to Harry and closed to the enemies, on the axes of the disc in Q12 metres.
    private struct Barrier {
        /// 191.6 to 198.8 and -96 to -90.3 in the old town.
        static let oldTown = Self(x: 784_794...814_284, z: -393_216 ... -369_868)
        /// -100 to -94.5 and -70.3 to -62 in the centre of the town.
        static let centre = Self(x: -409_600 ... -387_072, z: -287_948 ... -253_952)

        let x, z: ClosedRange<Int>

        init(x: ClosedRange<Int>, z: ClosedRange<Int>) {
            self.x = x
            self.z = z
        }

        init?(area: MapArea) {
            switch area.tag {
            case "THR": self = .oldTown
            case "SPR", "SPU": self = .centre
            default: return nil
            }
        }
    }

    /// The same map as an enemy finds it. Collision_TriggerFlagsLocationUpdate.
    func surrounding(enemyAt point: SIMD2<Float>) -> Self {
        guard let area, let barrier = Barrier(area: area), barrier.x.contains(GroanerMovement.q(point.x)),
            barrier.z.contains(GroanerMovement.q(-point.y))
        else { return self }

        var result = self
        result.surfaces = surfaces & ~Surfaces.objects | Surfaces.block
        return result
    }
}
