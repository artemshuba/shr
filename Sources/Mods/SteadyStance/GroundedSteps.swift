import SH1Assets
import SH1Game
import SHCore
import simd

/// Puts the boot that carries Harry on the floor while he moves. On the disc it hangs up to 5 cm over the floor in a
/// walk and goes as deep into it at the end of a stride in a run.
struct GroundedSteps: Sendable {
    /// What a sample needs. Both values fade where a clip begins or ends.
    private struct Footing {
        /// How far his whole body goes down, in units of the disc.
        var drop: Float = 0
        /// How much of the way to the floor his boots go, from 0 to 1.
        var weight: Float = 0

        func mixed(with other: Self, by t: Float) -> Self {
            Self(drop: drop + (other.drop - drop) * t, weight: weight + (other.weight - weight) * t)
        }
    }

    /// Up to about half of this height a boot is pulled to the floor, far above it a stride stays as it is. 4 cm in
    /// units of the disc.
    private static let reach: Float = 0.04 * PlantedBoots.unitsPerMetre

    private let legs: [Leg]
    /// The Y of the floor in the space of the skeleton.
    private let floor: Float
    /// How far Harry's origin is over the floor, in metres.
    var height: Float = 0
    /// How high Harry hangs over the floor in the clip of a key. Has only the keys of clips on his feet.
    private let heights: [Int: Float]

    init(_ hero: CharacterModel, legs: [Leg], floor: Float) {
        self.legs = legs
        self.floor = floor

        var heights = [Int: Float]()
        for motion in PlayerLocomotion.Motion.allCases {
            let keys = motion.track.keys
            guard keys.upperBound < hero.frameCount else { continue }

            let gaps = keys.map { key in
                let skeleton = hero.skeleton(of: hero.joints(at: key))
                return legs.map { floor - $0.sole(in: skeleton) }.min() ?? 0
            }
            // The median ignores the flight of a run or a jump and the few keys where a toe digs in.
            let height = gaps.sorted()[gaps.count / 2]
            for key in keys { heights[key] = height }
        }
        self.heights = heights
    }

    /// - Parameters:
    ///   - isPlanted: Whether something else has already put the boots of a sample on the floor.
    func adjust(
        _ skeleton: inout [Transform], at sample: PoseSample, from previous: PoseSample?, blend: Float,
        isPlanted: (PoseSample) -> Bool
    ) {
        var footing = footing(at: sample, isPlanted: isPlanted(sample))
        if let previous, blend < 1 {
            footing = self.footing(at: previous, isPlanted: isPlanted(previous)).mixed(with: footing, by: max(0, blend))
        }
        guard footing.weight > 0 else { return }

        let floor = floor + height * PlantedBoots.unitsPerMetre
        for joint in skeleton.indices { skeleton[joint].offset.y += footing.drop }
        for leg in legs {
            let gap = floor - leg.sole(in: skeleton)
            leg.move(by: [0, Self.pull(over: gap) * footing.weight, 0], in: &skeleton)
        }
    }

    private func footing(at sample: PoseSample, isPlanted: Bool) -> Footing {
        // The link between two clips of an encounter is a sample from a key of one to a key of the other.
        isPlanted
            ? Footing(weight: 1)
            : footing(at: sample.frame).mixed(with: footing(at: sample.next), by: sample.fraction)
    }

    private func footing(at key: Int) -> Footing {
        heights[key].map { Footing(drop: $0, weight: 1) } ?? Footing()
    }

    /// How far a boot goes down from a height over the floor. From below the floor it comes all the way up. The height
    /// that is left grows steadily and starts flat, so a boot lands and leaves without a jerk.
    private static func pull(over gap: Float) -> Float {
        gap <= 0 ? gap : gap * exp(-(gap / reach) * (gap / reach))
    }
}
