/// How the faces of a body mix with the picture behind them, WorldGfx_CharaModelTransparentSet and
/// WorldGfx_CharaModelMaterialSet.
package enum BodyLook: Equatable, Sendable {
    /// They cover it, except for those that only add light in every scene.
    case solid
    /// All of them add to it, BlendMode_Additive.
    case glows
    /// Half of each, BlendMode_Average.
    case blends
}
