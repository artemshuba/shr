import SHCore

/// Another way to draw the clips of a character, such as a smoother one. Only the picture follows it. The simulation
/// reads the keys of the disc.
package protocol PoseStyle: Sendable {
    /// The joints of a sample, each in the space of its parent, or `nil` to keep the keys of the disc.
    func joints(at sample: PoseSample) -> [Transform]?

    /// Corrects the finished skeleton.
    /// - Parameters:
    ///   - previous: The sample that a change of clips starts from.
    ///   - blend: How far that change has come, from 0 to 1.
    func adjust(_ skeleton: inout [Transform], at sample: PoseSample, from previous: PoseSample?, blend: Float)
}
