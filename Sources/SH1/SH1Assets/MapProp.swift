/// A part of the map that moves on its own. Its corners are around the origin, unturned, and the game places it.
package struct MapProp: Sendable {
    package enum Kind: Sendable, CaseIterable {
        /// The upper wheel of the wheelchair in the alley, in two models: the tire and the spokes.
        case wheel

        /// The models in the bank of the map's own sector.
        var models: [String] {
            switch self {
            case .wheel: ["WHEEL1_H", "WHEEL2_H"]
            }
        }

        var sector: String {
            switch self {
            case .wheel: "THRF906"
            }
        }
    }

    package let kind: Kind
    package let batches: [MapScene.Batch]
}
