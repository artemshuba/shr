import SHCore
import simd

/// Model-space contacts for HERO.ILM's two boots during the HB_BASE idle loop.
/// ANM translation is quantized in 4/256 m steps. Even after the pelvis
/// translation cancels most leg swing the soles can drift over 3 cm.
package struct HeroStance: Sendable {
    package static let frames = 503...542
    /// SHR's existing player placement, in metres above the collision plane.
    package static let originHeight: Float = 0.97

    private struct Foot: Sendable {
        let ankle, shin: Int
        let target: Transform
        let alongShin: SIMD3<Float>
    }
    private let left, right: Foot
    let rest: Motion.RestLoop

    init?(motion: Motion, points: [CharacterModel.Point]) {
        guard motion.frames > Self.frames.upperBound, motion.joints.count == 18 else { return nil }
        let reference = motion.pose(PoseSample(frame: Self.frames.lowerBound))
        func foot(_ ankle: Int) -> Foot? {
            let joint = motion.joints[ankle]
            let leg = joint.bind * motion.scale
            guard joint.parent == ankle - 1, joint.translation < 0, simd_length_squared(leg) > 0 else { return nil }
            var target = reference[ankle]
            // Disc Y points down. Rest each boot on its lowest mesh vertex.
            let sole = points.lazy.filter { $0.joint == ankle }
                .map { target.point($0.local).y }.max()
            guard let sole else { return nil }
            target.offset.y += Self.originHeight * 256 - sole
            return Foot(
                ankle: ankle, shin: joint.parent, target: target,
                alongShin: leg / simd_length_squared(leg))
        }
        guard let left = foot(14), let right = foot(17) else { return nil }
        self.left = left
        self.right = right
        // The four-second loop carries slow breathing and weight shifts.
        // Keep 0.25, 0.5 and 0.75 Hz before solving for the boot contacts.
        rest = Motion.RestLoop(motion: motion, frames: Self.frames, harmonics: 3)
    }

    func apply(
        to pose: inout [Transform], motion: Motion, sample: PoseSample,
        previous: PoseSample?, blend: Float
    ) {
        func idle(_ s: PoseSample) -> Bool {
            Self.frames.contains(s.frame) && Self.frames.contains(s.next)
        }
        // Fade only the idle correction. Pinning the blended pose would
        // pull a moving foot back to the idle stance during the first step.
        let source: [Transform]
        let weight: Float
        if let previous, blend < 1, idle(previous) != idle(sample) {
            source = motion.pose(idle(sample) ? sample : previous, rest: rest)
            weight = idle(sample) ? max(0, blend) : 1 - max(0, blend)
        } else {
            guard idle(sample) else { return }
            source = pose
            weight = 1
        }
        let l = (left.target.offset - source[left.ankle].offset) * weight
        let r = (right.target.offset - source[right.ankle].offset) * weight
        let shared = (l + r) * 0.5
        for i in pose.indices { pose[i].offset += shared }

        func plant(_ foot: Foot, _ delta: SIMD3<Float>) {
            let residual = delta - shared
            // Distribute the remaining error from zero at the knee to the
            // full correction at the ankle, keeping the trouser cuff attached.
            for axis in 0..<3 {
                pose[foot.shin].basis[axis] += residual * foot.alongShin[axis]
            }
            pose[foot.ankle].offset += residual
            pose[foot.ankle].basis += (foot.target.basis - source[foot.ankle].basis) * weight
        }
        plant(left, l)
        plant(right, r)
    }
}
