/// A picture of the disc that takes the place of the world.
package struct StoryPicture: Equatable, Sendable {
    package enum Subject: Equatable, Sendable {
        /// By `e_PaperMapIdx`.
        case paperMap(Int)
        /// By the number of its file.
        case file(Int)
    }

    /// A question stands over a paper map, which 11 of 16 parts of its light are left of.
    private static let mapShade = 5.0 / 16

    package let subject: Subject
    /// How much of the light of the picture is gone, from 0 to 1.
    package let shade: Double

    static func paperMap(_ map: Int) -> Self { Self(subject: .paperMap(map), shade: mapShade) }
}
