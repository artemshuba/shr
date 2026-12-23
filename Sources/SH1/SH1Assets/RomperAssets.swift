import Foundation

// MAP2_S02 has two additional pairs beyond the last named Romper row.
// Row 9 links through 21 to 12 when Harry escapes the hold.
package enum RomperMotion: Int, CaseIterable, Sendable {
    case still = 1, leap, land, miss, pin, collapse
    case pivotRight, pivotLeft, release, prone, tumble, crouch
    case run, creep, walk, down, turnRight, turnLeft, startRun, resumeRun, recover
}

/// JACK is the third enemy in the PAL Central Silent Hill outdoor overlay.
package struct RomperAssets: Sendable {
    package let model: CharacterModel
    package let tracks: EnemyTracks<RomperMotion>
    private let shapes: Data
    package let walk: [SIMD2<Int>]
    package let run: [SIMD2<Int>]
    package let runRate: Int
    /// HB_M2S02, Harry's clips for this map from key 676. The four pinned
    /// pairs end at key 934.
    package let harryBank: Data

    package func shape(_ first: Int, _ second: Int, fraction: Int, radius: Int? = nil) -> EnemyShape {
        EnemyShape(shapes, first: first, second: second, fraction: fraction, outer: radius)
    }

    init(_ library: Library) throws {
        model = try library.model("JACK")
        let rig = model.motion
        let parents = [-1, 0, 0, 1, 1, 4, 5, 1, 7, 8, 2, 10, 11, 2, 13, 14]
        guard rig.joints.map(\.parent) == parents, rig.frames == 163,
            rig.stride == 138, rig.scale == 2, rig.translations == 1,
            rig.joints.enumerated().allSatisfy({ index, joint in
                joint.rotation == index - 1 && joint.translation == (index < 3 ? 0 : -1)
            })
        else {
            throw FormatError("Unexpected JACK skeleton or animation bank.")
        }
        let map = try library.file("VIN/MAP2_S02.BIN")
        try Self.validate(map)
        try Self.validatePin(map)
        harryBank = try library.file("ANIM/HB_M2S02.ANM")
        try harryBank.check(0, (935 - OpeningTrack.firstMapFrame) * HeroAnimation.keySize)
        tracks = try EnemyTracks(map, at: 0x2339c, frames: rig.frames)
        shapes = map.subdata(in: 0x2368c..<(0x2368c + 84 * 20))
        func values(_ start: Int, count: Int) -> [SIMD2<Int>] {
            (0..<count).map { i in
                let first = Int(Int32(truncatingIfNeeded: map.u32(start + i * 8)))
                let second = Int(Int32(truncatingIfNeeded: map.u32(start + i * 8 + 4)))
                return SIMD2(first, second)
            }
        }
        walk = values(0x23d1c, count: 8)
        run = values(0x23d5c, count: 22)
        runRate = map.u32(0x23398)
    }

    static func validate(_ map: Data) throws {
        try map.check(0, 0x23d5c + 22 * 8)
        guard map.u32(0x1fe70) == 0x244cf08c, map.u32(0x1ff58) == 0x244bf0cc,
            map.u32(0x23398) == 24 * 4096
        else {
            throw FormatError("Unexpected JACK locomotion tables.")
        }
        guard map.u32(0x1c8) == 0x800e7af0, map.u32(0x1d15c) == 0x2463e9cc,
            map.u32(0x1f5c0) == 0x2442e70c, map.u32(0x1e8dc) == 0x24050036,
            map.u32(0x1e914) == 0x0c022732, map.u32(0x1f048) == 0x9463d5f0,
            map.u32(0x1f04c) == 0x24420055, map.u32(0x1f0e4) == 0x0c017c4e
        else {
            throw FormatError("Unexpected JACK update, grab or drain.")
        }
        let controls = [0, 0x8510, 0x8630, 0x89f8, 0x92f8, 0x9790, 0x9df4, 0x9f10, 0xa18c, 0xa230, 0xa238, 0xa478]
        for (i, offset) in controls.enumerated() {
            guard map.u32(0x2365c + i * 4) == (i == 0 ? 0 : 0x800e0000 + offset) else {
                throw FormatError("Unexpected JACK control \(i).")
            }
        }
        let first = (MapEvent.overlayBase + 0x2368c) & 0xffff
        for (site, row) in [
            (0x1fd3c, 0), (0x1f8e0, 1), (0x1f8f0, 6), (0x1f940, 7), (0x1fca4, 12),
            (0x1f990, 13), (0x1f9e0, 24), (0x1f9e8, 35), (0x1fb50, 40), (0x1fbd4, 49),
            (0x1fc78, 71), (0x1fbe4, 83),
        ] {
            guard map.u16(site) == first + row * 20 else {
                throw FormatError("Unexpected JACK collision table.")
            }
        }
    }

    /// Harry's rows for player states 37...44, in state order. Logical
    /// numbers 255...262 select them through the overlay's remap table.
    static func validatePin(_ map: Data) throws {
        try map.check(0, 0x216f4 + 40 * 8)
        let clips = map.u32(0x38) - MapEvent.overlayBase
        let remap = map.u32(0x3c) - MapEvent.overlayBase
        guard clips == 0x214e4, remap == 0x216f4 else { throw FormatError("Unknown MAP2_S02 player table.") }

        let rows = [805...811, 812...825, 826...832, 833...846, 847...873, 874...900, 901...918, 919...934]
        for (i, keys) in rows.enumerated() {
            let status = 90 + 2 * i
            let item = remap + (7 + i) * 8, link = clips + (status - 76) * 16, active = link + 16
            // The hold loops at the rate of Player_VariableAnimDurationGet.
            let loop = i == 1 || i == 3
            let flags = loop ? 0xff0100 : (status + 1) << 16
            guard map.u8(item) == status, map.u16(item + 2) == 255 + i,
                map.u16(item + 4) == keys.lowerBound, map.u16(item + 6) == keys.upperBound,
                map.u32(link) == 0x800446e8, map.u32(link + 4) == status + ((status + 1) << 16),
                map.u32(link + 8) == 15 * 4096, map.u16(link + 12) == 65535, map.u16(link + 14) == keys.lowerBound,
                map.u32(active) == (loop ? 0x8004457c : 0x80044434), map.u32(active + 4) == status + 1 + flags,
                map.u32(active + 8) == (loop ? 0x800702cc : 15 * 4096),
                map.u16(active + 12) == keys.lowerBound, map.u16(active + 14) == keys.upperBound
            else {
                throw FormatError("Unexpected pinned animation pair \(status).")
            }
        }
    }
}
