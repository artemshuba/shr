import SH1Assets
import SHCore
import simd

/// Model-space contacts for HERO.ILM's two boots during the HB_BASE idle loop.
/// ANM translation is quantized in 4/256 m steps. Even after the pelvis
/// translation cancels most leg swing the soles can drift over 3 cm.
struct PlantedBoots: PoseStyle {
    private struct Foot: Sendable {
        let ankle, shin: Int
        let target: Transform
        let alongShin: SIMD3<Float>
    }

    /// The ankles in the skeleton of HB_BASE. The shin comes right before each.
    private static let ankles = (left: 14, right: 17)
    private static let jointCount = 18
    /// The four-second loop carries slow breathing and weight shifts. These keep 0.25, 0.5 and 0.75 Hz.
    private static let harmonics = 3
    /// Units of the disc in a metre.
    private static let unitsPerMetre: Float = 256

    private let hero: CharacterModel
    private let rest: RestLoop
    private let left, right: Foot

    /// `nil` for a model with another skeleton or other clips than Harry.
    init?(_ hero: CharacterModel) {
        let frames = HeroStance.frames
        guard hero.name == "HERO", hero.motionPath == "ANIM/HB_BASE.ANM", hero.jointCount == Self.jointCount,
            hero.frameCount > frames.upperBound
        else { return nil }

        let joints = hero.joints(at: frames.lowerBound)
        let reference = hero.skeleton(of: joints)
        let corners = hero.skin.parts.flatMap(\.corners)
        func foot(_ ankle: Int) -> Foot? {
            let leg = joints[ankle].offset
            var target = reference[ankle]
            // Disc Y points down. Rest each boot on its lowest mesh vertex.
            let sole = corners.lazy.filter { $0.joint == ankle }.map { target.point($0.point).y }.max()
            guard let sole, simd_length_squared(leg) > 0 else { return nil }

            target.offset.y += hero.rootHeight * Self.unitsPerMetre - sole
            return Foot(ankle: ankle, shin: ankle - 1, target: target, alongShin: leg / simd_length_squared(leg))
        }
        guard let left = foot(Self.ankles.left), let right = foot(Self.ankles.right) else { return nil }

        self.hero = hero
        self.left = left
        self.right = right
        rest = RestLoop(model: hero, frames: frames, harmonics: Self.harmonics)
    }

    func joints(at sample: PoseSample) -> [Transform]? { rest.joints(at: sample) }

    func adjust(_ skeleton: inout [Transform], at sample: PoseSample, from previous: PoseSample?, blend: Float) {
        // Fade only the idle correction. Pinning the blended pose would
        // pull a moving foot back to the idle stance during the first step.
        let source: [Transform]
        let weight: Float
        if let previous, blend < 1, rest.contains(previous) != rest.contains(sample) {
            guard let joints = rest.joints(at: rest.contains(sample) ? sample : previous) else { return }

            source = hero.skeleton(of: joints)
            weight = rest.contains(sample) ? max(0, blend) : 1 - max(0, blend)
        } else {
            guard rest.contains(sample) else { return }

            source = skeleton
            weight = 1
        }

        let l = (left.target.offset - source[left.ankle].offset) * weight
        let r = (right.target.offset - source[right.ankle].offset) * weight
        let shared = (l + r) * 0.5
        for i in skeleton.indices { skeleton[i].offset += shared }

        func plant(_ foot: Foot, _ delta: SIMD3<Float>) {
            let residual = delta - shared
            // Distribute the remaining error from zero at the knee to the
            // full correction at the ankle, keeping the trouser cuff attached.
            for axis in 0..<3 { skeleton[foot.shin].basis[axis] += residual * foot.alongShin[axis] }
            skeleton[foot.ankle].offset += residual
            skeleton[foot.ankle].basis += (foot.target.basis - source[foot.ankle].basis) * weight
        }
        plant(left, l)
        plant(right, r)
    }
}
