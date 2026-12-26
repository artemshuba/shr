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
        /// The wall of the mall that the Twinfeeler leaves whole, and the rifle in a window next to it.
        case mallWall, huntingRifle
        /// The stairs of the roof after they have fallen down.
        case fallenStairs
        /// The horses of the merry-go-round, which rise and fall: of the outer ring and of the inner one.
        case outerHorse, innerHorse
        /// What turns around them: the wall with the stripes on it, the gate, a piece of the fence and a column.
        case carouselWall, carouselStripes, carouselGate, carouselFence, carouselColumn
        /// Cybil's wheelchair next to the merry-go-round.
        case carouselChair
        /// What Harry runs through after the last fight, one piece of each: the way out of the other world, what is
        /// under it, and the way out of the real one.
        case otherWay, otherDepths, realWay
        /// The baby that the woman holds out to him.
        case baby

        /// What stands in a map before anything has happened.
        static let start: [Kind] = [
            .window, .knife, .flashlight, .map, .radio, .mallWall, .huntingRifle, .fallenStairs,
        ]
        /// What a scene takes away from a map without its story.
        static let leaving: [Kind] = [.carouselChair]

        /// 0xFE1F, 4096 units a turn.
        private static let chairYaw = -481

        /// The place in the world. Nil for a part that the game moves: its corners are around the origin, unturned.
        package var isPlaced: Bool {
            switch self {
            case .wheel, .pitWheel, .pitSphere, .outerHorse, .innerHorse, .carouselWall, .carouselStripes,
                .carouselGate, .carouselFence, .carouselColumn, .otherWay, .otherDepths, .realWay, .baby:
                false
            default: true
            }
        }

        package var models: [String] {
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
            case .mallWall: ["MAL6_27_"]
            case .huntingRifle: ["MAL5_21_"]
            case .fallenStairs: ["KIDN05_H"]
            case .outerHorse: ["UMA2_HID"]
            case .innerHorse: ["UMA1_HID"]
            case .carouselWall: ["MGR_KOYA"]
            case .carouselStripes: ["MGR_STR_"]
            case .carouselGate: ["SAKU2_BA"]
            case .carouselFence: ["SAK_POL_"]
            case .carouselColumn: ["MGR_DRL_", "DRL2_ILI"]
            case .carouselChair: ["CHAIR_HI"]
            case .otherWay: ["URA_HIDE"]
            case .otherDepths: ["UNDER_HI"]
            case .realWay: ["REAL_HID"]
            case .baby: ["BABY_HID"]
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
            case .mallWall: "SPU0303"
            case .huntingRifle: "SPU0203"
            case .fallenStairs: "SPUFD02"
            case .outerHorse, .innerHorse, .carouselWall, .carouselStripes, .carouselGate, .carouselFence,
                .carouselColumn, .carouselChair:
                "APU0002"
            case .otherWay, .otherDepths, .realWay: "ER02FC"
            case .baby: "ER03FD"
            }
        }

        /// The location that has this part.
        var location: Location {
            switch self {
            case .wheel: .opening
            case .pitWheel, .pitSphere: .boilerRoom
            case .mallWall, .huntingRifle: .mall
            case .fallenStairs: .roof
            case .outerHorse, .innerHorse, .carouselWall, .carouselStripes, .carouselGate, .carouselFence,
                .carouselColumn, .carouselChair:
                .carousel
            case .otherWay, .otherDepths, .realWay, .baby: .nowhere
            default: .cafe
            }
        }

        /// MAP0_S01, MAP4_S03, MAP4_S05 and MAP6_S04 supply these separately from the static buffers of their sectors.
        /// In metres with Y down.
        var transform: Transform {
            switch self {
            case _ where !isPlaced: Transform()
            case .window, .windowOutside, .brokenWindow: Transform(offset: [0, 0, 280])
            case .knife: Self.stands([5.09, -1.01, 274.12], yaw: 32)
            case .flashlight: Self.stands([5.18, -1, 267.28], yaw: 111, pitch: -3)
            case .map: Self.stands([5.24, -1, 267.21], yaw: 57)
            case .radio: Self.stands([2.31, -0.6, 273.95], yaw: 147)
            case .nearDrink: Self.stands([5.1, -1, 273.7], yaw: 51.94)
            case .farDrink: Self.stands([4.95, -1, 267.5], yaw: 68.99)
            case .mallWall: Self.stands([132, -0.75, 140], yaw: 90, pitch: 90)
            case .huntingRifle: Self.stands([117.2464, -0.685, 145.896], yaw: 243, pitch: -36, roll: 60.21)
            case .fallenStairs: Self.stands([-114.89, 5, 108.36], yaw: 0)
            case .carouselChair: Self.stands([22.8, 0, 96.6], yaw: Float(Self.chairYaw) * 360 / 4096)
            default: Transform()
            }
        }

        private static func stands(
            _ point: SIMD3<Float>, yaw: Float, pitch: Float = 0, roll: Float = 0
        ) -> Transform {
            let turn = simd_quatf(angle: yaw * .pi / 180, axis: [0, 1, 0])
            let tilt = simd_quatf(angle: pitch * .pi / 180, axis: [1, 0, 0])
            let lean = simd_quatf(angle: roll * .pi / 180, axis: [0, 0, 1])
            return Transform(basis: simd_float3x3(turn * tilt * lean), offset: point)
        }
    }

    package let kind: Kind
    package let batches: [MapScene.Batch]
    /// What shines by itself: the band around the columns of the merry-go-round.
    package let glows: [MapScene.Batch]
}
