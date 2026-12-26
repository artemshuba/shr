import SH1Assets
import simd

/// One of Harry's legs, which can put its boot elsewhere without coming apart at the knee or the trouser cuff.
struct Leg: Sendable {
    /// The joints of the skeleton of HB_BASE.
    let ankle, shin, thigh: Int
    /// The corners of the boot in the space of the ankle.
    private let boot: [SIMD3<Float>]
    /// Dot products with these grow from 0 at the start of a bone to 1 at its end.
    private let alongShin, alongThigh: SIMD3<Float>

    /// `nil` for a leg without a boot or without length.
    ///
    /// - Parameters:
    ///   - ankle: The shin comes right before it and the thigh before that.
    ///   - joints: Any key of the model, each joint in the space of its parent.
    init?(ankle: Int, of hero: CharacterModel, joints: [Transform]) {
        let shin = ankle - 1, thigh = ankle - 2
        let corners = hero.skin.parts.flatMap(\.corners).filter { $0.joint == ankle }.map(\.point)
        let shinBone = joints[ankle].offset, thighBone = joints[shin].offset
        guard !corners.isEmpty, simd_length_squared(shinBone) > 0, simd_length_squared(thighBone) > 0 else {
            return nil
        }

        self.ankle = ankle
        self.shin = shin
        self.thigh = thigh
        boot = Array(Set(corners))
        alongShin = shinBone / simd_length_squared(shinBone)
        alongThigh = thighBone / simd_length_squared(thighBone)
    }

    /// The Y of the lowest corner of the boot. On the disc Y points down.
    func sole(at ankle: Transform) -> Float {
        boot.reduce(-Float.infinity) { max($0, ankle.point($1).y) }
    }

    func sole(in skeleton: [Transform]) -> Float { sole(at: skeleton[ankle]) }

    /// Moves the boot. The thigh and the shin each take half of the way and stay attached at both ends.
    func move(by way: SIMD3<Float>, in skeleton: inout [Transform]) {
        let half = way / 2
        for axis in 0..<3 {
            skeleton[thigh].basis[axis] += half * alongThigh[axis]
            skeleton[shin].basis[axis] += half * alongShin[axis]
        }
        skeleton[shin].offset += half
        skeleton[ankle].offset += way
    }
}
