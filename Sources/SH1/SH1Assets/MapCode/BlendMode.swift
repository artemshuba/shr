/// `e_BlendMode`: how a transparent face mixes with the picture behind it.
package enum BlendMode: Int, Sendable {
    /// Half of each.
    case average
    /// The face adds its light.
    case additive
    /// The face takes its light away.
    case subtractive
}
