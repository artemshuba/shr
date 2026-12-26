/// What the scenes have changed about the faces of a character: WorldGfx_CharaModelTransparentSet and
/// WorldGfx_CharaModelMaterialSet. It holds until the model comes from the disc again.
struct BlendChoice: Sendable {
    /// Nil as long as the faces tell it themselves.
    var isTransparent: Bool?
    /// Nil for the one in the table of the characters.
    var mode: BlendMode?
}
