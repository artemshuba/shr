/// How the faces of a body mix with the picture behind them, WorldGfx_CharaModelTransparentSet and
/// WorldGfx_CharaModelMaterialSet.
package enum BodyLook: Equatable, Sendable {
    /// They cover it.
    case solid
    /// They add to it, BlendMode_Additive. The light of the body fades with the share that is gone, from 0 to 1.
    case glows(fade: Float)
    /// Half of each, BlendMode_Average.
    case blends
}
