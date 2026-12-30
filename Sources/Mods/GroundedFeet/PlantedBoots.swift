import SH1Assets
import SHCore
import simd

/// Keeps HERO.ILM's two boots on the floor, in one place during the HB_BASE idle loop and step by step while Harry moves.
/// ANM translation is quantized in 4/256 m steps. Even after the pelvis
/// translation cancels most leg swing the soles can drift over 3 cm.
struct PlantedBoots: PoseStyle {
    private struct Foot: Sendable {
        let leg: Leg
        let target: Transform
    }

    /// The ankles in the skeleton of HB_BASE.
    private static let ankles = (left: 14, right: 17)
    private static let jointCount = 18
    /// The four-second loop carries slow breathing and weight shifts. These keep 0.25, 0.5 and 0.75 Hz.
    private static let harmonics = 3
    /// Units of the disc in a metre.
    static let unitsPerMetre: Float = 256

    private let hero: CharacterModel
    private let rest: RestLoop
    private let left, right: Foot
    private var steps: GroundedSteps

    /// `nil` for a model with another skeleton or other clips than Harry.
    init?(_ hero: CharacterModel) {
        let frames = HeroStance.frames
        guard hero.name == "HERO", hero.motionPath == "ANIM/HB_BASE.ANM", hero.jointCount == Self.jointCount,
            hero.frameCount > frames.upperBound
        else { return nil }

        let joints = hero.joints(at: frames.lowerBound)
        let reference = hero.skeleton(of: joints)
        // Disc Y points down.
        let floor = hero.rootHeight * Self.unitsPerMetre
        func foot(_ ankle: Int) -> Foot? {
            guard let leg = Leg(ankle: ankle, of: hero, joints: joints) else { return nil }

            // Rest each boot on its lowest mesh vertex.
            var target = reference[ankle]
            target.offset.y += floor - leg.sole(at: target)
            return Foot(leg: leg, target: target)
        }
        guard let left = foot(Self.ankles.left), let right = foot(Self.ankles.right) else { return nil }

        self.hero = hero
        self.left = left
        self.right = right
        rest = RestLoop(model: hero, frames: frames, harmonics: Self.harmonics)
        steps = GroundedSteps(hero, legs: [left.leg, right.leg], floor: floor)
    }

    func joints(at sample: PoseSample) -> [Transform]? { rest.joints(at: sample) }

    func raised(by height: Float) -> any PoseStyle {
        var style = self
        style.steps.height = height
        return style
    }

    func adjust(_ skeleton: inout [Transform], at sample: PoseSample, from previous: PoseSample?, blend: Float) {
        plant(&skeleton, at: sample, from: previous, blend: blend)
        steps.adjust(&skeleton, at: sample, from: previous, blend: blend, isPlanted: rest.contains)
    }

    /// Holds both boots in their places of the idle loop.
    private func plant(
        _ skeleton: inout [Transform], at sample: PoseSample, from previous: PoseSample?, blend: Float
    ) {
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

        let l = (left.target.offset - source[left.leg.ankle].offset) * weight
        let r = (right.target.offset - source[right.leg.ankle].offset) * weight
        let shared = (l + r) * 0.5
        for i in skeleton.indices { skeleton[i].offset += shared }

        func place(_ foot: Foot, _ delta: SIMD3<Float>) {
            foot.leg.move(by: delta - shared, in: &skeleton)
            let ankle = foot.leg.ankle
            skeleton[ankle].basis += (foot.target.basis - source[ankle].basis) * weight
        }
        place(left, l)
        place(right, r)
    }
}
