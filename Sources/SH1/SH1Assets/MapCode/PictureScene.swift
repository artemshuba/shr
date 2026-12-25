/// A picture that takes the place of the world until Harry has seen enough.
package struct PictureScene: Sendable, Equatable {
    /// The number of its file.
    package let file: Int
    /// How fast the world and the picture fade, in Q12. Zero is the usual pace.
    package let worldFade, pictureFade: Int
    /// The pages over the bright picture. Nil waits for a button instead.
    package let message: Int?
    /// More pages, over the picture at less than a fifth of its brightness.
    package let dimmedMessage: Int?
}
