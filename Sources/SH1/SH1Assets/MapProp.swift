import simd

/// A part of the map that the game shows, hides or moves on its own.
package struct MapProp: Sendable {
    package enum Kind: Sendable, CaseIterable {
        /// The upper wheel of the wheelchair in the alley, in two models: the tire and the spokes.
        case wheel
        /// The window of the café as Harry finds it, from the street while the Air Screamer comes, and broken.
        case window, windowOutside, brokenWindow
        case knife, flashlight, map, radio
        /// The health drinks, on the counter by the door and at its far end.
        case nearDrink, farDrink
        /// The two rings that turn over and in the fire of the boiler room.
        case pitWheel, pitSphere

        /// What stands in the café before anything has happened.
        static let cafeStart: [Kind] = [.window, .knife, .flashlight, .map, .radio]

        /// The place in the world. Nil for a part that the game moves: its corners are around the origin, unturned.
        package var isPlaced: Bool {
            switch self {
            case .wheel, .pitWheel, .pitSphere: false
            default: true
            }
        }

        var models: [String] {
            switch self {
            case .wheel: ["WHEEL1_H", "WHEEL2_H"]
            case .window: ["IN1_HIDE", "IN_BLD1_"]
            case .windowOutside: ["OUT1_HID", "OUT_BLD_"]
            case .brokenWindow: ["IN1_HIDE", "BRK_BLD1", "BRK_GLS1", "BRK_GLS2"]
            case .knife: ["KNIFE_HI"]
            case .flashlight: ["FLASH_HI"]
            case .map: ["MAP_HIDE"]
            case .radio: ["RADIO_HI"]
            case .nearDrink, .farDrink: ["DRINK_NE"]
            case .pitWheel: ["WHEEL_HI"]
            case .pitSphere: ["SPHERE_H"]
            }
        }

        /// The sector whose bank has the models. Nil for those of every map.
        var sector: String? {
            switch self {
            case .wheel: "THRF906"
            case .window, .brokenWindow: "THR0006"
            case .windowOutside, .knife, .flashlight, .map, .radio: "THRFF06"
            case .nearDrink, .farDrink: nil
            case .pitWheel, .pitSphere: "SU00FF"
            }
        }

        /// The location that has this part.
        var location: Location {
            switch self {
            case .wheel: .opening
            case .pitWheel, .pitSphere: .boilerRoom
            default: .cafe
            }
        }

        /// MAP0_S01 supplies these separately from the static buffers of its sectors. In metres with Y down.
        var transform: Transform {
            switch self {
            case .wheel, .pitWheel, .pitSphere: Transform()
            case .window, .windowOutside, .brokenWindow: Transform(offset: [0, 0, 280])
            case .knife: Self.stands([5.09, -1.01, 274.12], yaw: 32)
            case .flashlight: Self.stands([5.18, -1, 267.28], yaw: 111, pitch: -3)
            case .map: Self.stands([5.24, -1, 267.21], yaw: 57)
            case .radio: Self.stands([2.31, -0.6, 273.95], yaw: 147)
            case .nearDrink: Self.stands([5.1, -1, 273.7], yaw: 51.94)
            case .farDrink: Self.stands([4.95, -1, 267.5], yaw: 68.99)
            }
        }

        private static func stands(_ point: SIMD3<Float>, yaw: Float, pitch: Float = 0) -> Transform {
            let turn = simd_quatf(angle: yaw * .pi / 180, axis: [0, 1, 0])
            let tilt = simd_quatf(angle: pitch * .pi / 180, axis: [1, 0, 0])
            return Transform(basis: simd_float3x3(turn * tilt), offset: point)
        }
    }

    package let kind: Kind
    package let batches: [MapScene.Batch]
}
