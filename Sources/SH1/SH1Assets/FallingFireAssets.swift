import Foundation

/// The pictures of the fire that falls around Harry at the end of MAP7_S03, and where it comes from.
package struct FallingFireAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `D_800EC53C`, `D_800EC5A8`, `D_800EC614`, `D_800EC680` and `D_800EC6EC`
        static let spark = 0x22e88, shred = 0x22ef4, wisp = 0x22f60, flame = 0x22fcc, streak = 0x23038
        /// `D_800EB008` and `D_800EB00C`
        static let sounds = 0x21954
        // The tables hold a pointer for each step of a scene.
        /// `D_800ED8B0`
        static let incubatorDies = 0x24200
        /// `D_800ED7E0`
        static let incubusDies = 0x24130
        /// `D_800ED984`
        static let escape = 0x242d4
    }

    /// The scenes with fire.
    package enum Scene: CaseIterable, Sendable {
        /// The Incubator dies, func_800E7380.
        case incubatorDies
        /// The Incubus dies and leaves the baby behind, func_800E62CC.
        case incubusDies
        /// Harry runs away with the baby, func_800E86BC.
        case escape

        fileprivate var table: Int {
            switch self {
            case .incubatorDies: Offset.incubatorDies
            case .incubusDies: Offset.incubusDies
            case .escape: Offset.escape
            }
        }

        /// How many steps have a place in the table.
        fileprivate var stepCount: Int {
            switch self {
            case .incubatorDies: 13
            case .incubusDies: 42
            case .escape: 12
            }
        }
    }

    /// Where fire begins to fall, `s_800ED7E0_ptr` in the decompilation.
    package struct Source: Equatable, Sendable {
        private enum Field {
            static let radii = 0x0c, ages = 0x14, sizes = 0x1c, shape = 0x24, kind = 0x28
            static let drift = 0x2c, fading = 0x30, density = 0x34, flags = 0x38
        }

        /// What it makes.
        package enum Kind: Int, Sendable {
            /// Flames that fall.
            case falling = 0
            /// Flames that burn on the ground.
            case burning = 1
            /// Nothing. All the fire goes out, and the random numbers start over.
            case clearing = 99
        }

        private enum Flag { static let continues = 1, startsOnce = 2 }

        fileprivate static let size = 0x3c

        /// The middle of a ring, native Q12.
        package let place: SIMD3<Int>
        /// The inner and the outer radius of the ring, Q12.
        package let radii: SIMD2<Int>
        /// How long a flame has fallen at least and at most as it appears, Q12 seconds.
        package let ages: SIMD2<Int>
        /// The smallest and the largest flame, Q12.
        package let sizes: SIMD2<Int>
        package let kind: Kind
        /// How fast its flames move along the Z axis, native Q12 metres a second.
        package let drift: Int
        /// How many flames a square metre gets in a second, Q12.
        package let density: Int
        /// Whether it works only once, on the first frame of its step. It makes the flames of all its ages then.
        package let startsOnce: Bool
        /// Whether the step has another source after this one.
        fileprivate let continues: Bool

        init(_ map: Data, at start: Int) throws {
            try map.check(start, Field.flags + 4)
            func pair(_ field: Int) -> SIMD2<Int> { [map.i32(start + field), map.i32(start + field + 4)] }

            place = SIMD3(map.i32(start), map.i32(start + 4), map.i32(start + 8))
            radii = pair(Field.radii)
            ages = pair(Field.ages)
            sizes = pair(Field.sizes)
            drift = map.i32(start + Field.drift)
            density = map.i32(start + Field.density)
            let flags = map.u32(start + Field.flags)
            continues = flags & Flag.continues != 0
            startsOnce = flags & Flag.startsOnce != 0
            // Every one is a ring whose flames keep their light.
            guard let kind = Kind(rawValue: map.i32(start + Field.kind)), flags <= Flag.continues | Flag.startsOnce,
                map.u32(start + Field.shape) == 0, map.u32(start + Field.fading) == 0,
                kind == .clearing || radii.x < radii.y && sizes.x < sizes.y
            else { throw FormatError("Unexpected source of fire in MAP7_S03.") }

            self.kind = kind
        }
    }

    /// What flies apart as a flame hits the ground.
    package let spark: LightningSprite
    /// Comes off a flame that falls.
    package let shred: LightningSprite
    /// Rises from a flame on the ground.
    package let wisp: LightningSprite
    package let flame: LightningSprite
    /// A flame that falls.
    package let streak: LightningSprite
    /// How long flames that have sounded keep others silent, Q12 seconds.
    package let soundWaits: SIMD2<Int>
    /// The sources by the step of a scene.
    private let sources: [Scene: [[Source]]]

    init(_ map: Data) throws {
        spark = try LightningSprite(map, at: Offset.spark)
        shred = try LightningSprite(map, at: Offset.shred)
        wisp = try LightningSprite(map, at: Offset.wisp)
        flame = try LightningSprite(map, at: Offset.flame)
        streak = try LightningSprite(map, at: Offset.streak)
        soundWaits = SIMD2(map.i32(Offset.sounds), map.i32(Offset.sounds + 4))
        guard [flame, streak].allSatisfy({ $0.loops && $0.frames.count == 8 }),
            [spark, shred, wisp].allSatisfy({ !$0.loops && $0.frames.count == 8 })
        else { throw FormatError("Unexpected fire in MAP7_S03.") }

        sources = try Dictionary(
            uniqueKeysWithValues: Scene.allCases.map { scene in
                (scene, try (0..<scene.stepCount).map { try Self.sources(map, at: scene.table + $0 * 4) })
            })
    }

    /// Where fire comes from in a step of a scene.
    package func sources(_ scene: Scene, step: Int) -> [Source] {
        guard let steps = sources[scene], steps.indices.contains(step) else { return [] }

        return steps[step]
    }

    private static func sources(_ map: Data, at pointer: Int) throws -> [Source] {
        try map.check(pointer, 4)
        guard map.u32(pointer) != 0 else { return [] }

        var sources = [Source](), start = map.u32(pointer) - MapEvent.overlayBase
        repeat {
            sources.append(try Source(map, at: start))
            start += Source.size
        } while sources.last?.continues == true
        return sources
    }
}
