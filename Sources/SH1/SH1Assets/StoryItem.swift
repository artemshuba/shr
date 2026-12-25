/// A thing that turns in front of the camera while the game asks whether Harry takes it, by its `e_InvItemId`.
package struct StoryItem: RawRepresentable, Hashable, Sendable {
    package static let healthDrink = Self(rawValue: 32)
    package static let firstAidKit = Self(rawValue: 33)
    package static let ampoule = Self(rawValue: 34)
    package static let examinationRoomKey = Self(rawValue: 75)
    package static let knife = Self(rawValue: 128)
    package static let handgun = Self(rawValue: 160)
    package static let handgunBullets = Self(rawValue: 192)
    package static let rifleShells = Self(rawValue: 193)
    package static let shotgunShells = Self(rawValue: 194)
    package static let flashlight = Self(rawValue: 224)
    package static let radio = Self(rawValue: 225)
    package static let gasoline = Self(rawValue: 226)

    /// What Harry can take in the café.
    static let cafe: [Self] = [.knife, .flashlight, .radio, .healthDrink]

    package let rawValue: Int

    package init(rawValue: Int) { self.rawValue = rawValue }
}
