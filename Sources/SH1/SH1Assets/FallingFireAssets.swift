import Foundation

/// The pictures of the fire that falls around Harry as the boss of MAP7_S03 dies, and where it comes from.
package struct FallingFireAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `D_800EC53C`, `D_800EC5A8`, `D_800EC614`, `D_800EC680` and `D_800EC6EC`
        static let spark = 0x22e88, shred = 0x22ef4, wisp = 0x22f60, flame = 0x22fcc, streak = 0x23038
        /// `D_800EB008` and `D_800EB00C`
        static let sounds = 0x21954
        /// `D_800ED8B0`, a source for each step of the scene in func_800E7380.
        static let sources = 0x24200
    }

    /// Where fire begins to fall, `s_800ED7E0_ptr` in the decompilation.
    package struct Source: Equatable, Sendable {
        private enum Field {
            static let radii = 0x0c, ages = 0x14, sizes = 0x1c, shape = 0x24, kind = 0x28
            static let drift = 0x2c, fading = 0x30, density = 0x34, flags = 0x38
        }

        /// The middle of a ring, native Q12.
        package let place: SIMD3<Int>
        /// The inner and the outer radius of the ring, Q12.
        package let radii: SIMD2<Int>
        /// How long a flame has fallen at least and at most as it appears, Q12 seconds.
        package let ages: SIMD2<Int>
        /// The smallest and the largest flame, Q12.
        package let sizes: SIMD2<Int>
        /// How many flames a square metre gets in a second, Q12.
        package let density: Int

        init(_ map: Data, at start: Int) throws {
            try map.check(start, Field.flags + 4)
            func pair(_ field: Int) -> SIMD2<Int> { [map.i32(start + field), map.i32(start + field + 4)] }

            place = SIMD3(map.i32(start), map.i32(start + 4), map.i32(start + 8))
            radii = pair(Field.radii)
            ages = pair(Field.ages)
            sizes = pair(Field.sizes)
            density = map.i32(start + Field.density)
            // A ring of falling flames that neither drift nor fade.
            let others = [Field.shape, Field.kind, Field.drift, Field.fading, Field.flags]
            guard others.allSatisfy({ map.u32(start + $0) == 0 }), radii.x < radii.y, sizes.x < sizes.y else {
                throw FormatError("Unexpected source of fire in MAP7_S03.")
            }
        }
    }

    /// The steps of func_800E7380 that fire falls in.
    package static let steps = 6...11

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
    package let source: Source

    init(_ map: Data) throws {
        spark = try LightningSprite(map, at: Offset.spark)
        shred = try LightningSprite(map, at: Offset.shred)
        wisp = try LightningSprite(map, at: Offset.wisp)
        flame = try LightningSprite(map, at: Offset.flame)
        streak = try LightningSprite(map, at: Offset.streak)
        soundWaits = SIMD2(map.i32(Offset.sounds), map.i32(Offset.sounds + 4))
        let pointers = Self.steps.map { map.u32(Offset.sources + $0 * 4) }
        guard let first = pointers.first, pointers.allSatisfy({ $0 == first }),
            map.u32(Offset.sources + (Self.steps.lowerBound - 1) * 4) == 0,
            map.u32(Offset.sources + (Self.steps.upperBound + 1) * 4) == 0,
            [flame, streak].allSatisfy({ $0.loops && $0.frames.count == 8 }),
            [spark, shred, wisp].allSatisfy({ !$0.loops && $0.frames.count == 8 })
        else { throw FormatError("Unexpected fire in MAP7_S03.") }

        source = try Source(map, at: first - MapEvent.overlayBase)
    }
}
