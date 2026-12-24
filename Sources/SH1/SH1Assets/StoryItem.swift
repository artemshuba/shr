/// A thing that turns in front of the camera while the game asks whether Harry takes it.
package enum StoryItem: Sendable, CaseIterable {
    case knife, flashlight, radio, healthDrink

    /// The angles of `Gfx_PickupItemAnimate` around the X and Z axes, in radians.
    package var tilt: SIMD2<Float> {
        switch self {
        case .knife, .flashlight, .healthDrink: [.pi / 4, 0]
        case .radio: [5 * .pi / 4, .pi]
        }
    }

    var path: String {
        switch self {
        case .knife: "ITEM/UNQ80.TMD"
        case .flashlight: "ITEM/UNQE0.TMD"
        case .radio: "ITEM/UNQE1.TMD"
        case .healthDrink: "ITEM/UNQ21.TMD"
        }
    }

    /// The row of the shared texture's palettes.
    var palette: Int {
        switch self {
        case .knife: 4
        case .flashlight: 11
        case .radio: 15
        case .healthDrink: 1
        }
    }
}
