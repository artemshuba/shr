/// The two enemies that puppet_nurse.c moves. They differ in the model, the rates of a few motions, the voice and
/// their traits.
package enum PuppetSpecies: CaseIterable, Sendable {
    case nurse, doctor

    /// How many heads and how many sets of palettes the model has.
    var looks: (heads: Int, palettes: Int) { self == .nurse ? (3, 3) : (1, 1) }

    /// Both use the animation bank of PRS.
    var model: String { self == .nurse ? "PRS" : "PRSD" }
}
