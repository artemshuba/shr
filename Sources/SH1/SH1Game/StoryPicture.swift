import SH1Assets

/// A picture of the disc that takes the place of the world.
package struct StoryPicture: Equatable, Sendable {
    package enum Subject: Equatable, Sendable {
        /// By `e_PaperMapIdx`.
        case paperMap(Int)
        /// By the number of its file.
        case file(Int)
        /// One file over another. The share of the first is from 0 to 1.
        case blend(Int, over: Int, share: Double)
        /// A paper map as a scene shows it.
        case map(SceneMap)
        /// Things that a scene turns before the camera of the inventory.
        case things(ThingPicture)
    }

    /// A question stands over a paper map, which 11 of 16 parts of its light are left of.
    private static let mapShade = 5.0 / 16
    private static let fullLight = 128

    package let subject: Subject
    /// How much of the light of the picture is gone, from 0 to 1.
    package let shade: Double
    /// What lies over ``subject`` in its own light, from the back to the front.
    package internal(set) var faces = [PictureFace]()

    /// - Parameter light: What is left of the light of the picture, of 128.
    init(_ subject: Subject, light: Int = 128) {
        self.subject = subject
        shade = 1 - Double(min(light, Self.fullLight)) / Double(Self.fullLight)
    }

    private init(subject: Subject, shade: Double) {
        self.subject = subject
        self.shade = shade
    }

    static func file(_ file: Int, shade: Double) -> Self { Self(subject: .file(file), shade: shade) }

    static func paperMap(_ map: Int) -> Self { Self(subject: .paperMap(map), shade: mapShade) }
}
