import Foundation

package enum CreeperMotion: Int, CaseIterable, Sendable {
    case recover = 1, attack, deathFront, deathBack, recoil, unused
    case knockedFront, knockedBack, proneFront, proneBack
    case idle, windup, walk, deadFront, deadBack, fatalFront, fatalBack
}

/// COC on SLES-01514. Both sewer enemies are dispatched by MAP5_S00,
/// but each has its own update, animation bank and collision records.
package struct CreeperAssets: Sendable {
    package let model: CharacterModel
    package let tracks: EnemyTracks<CreeperMotion>
    private let shapes: Data
    let footClips: Data

    package func shape(_ first: Int, _ second: Int, fraction: Int) -> EnemyShape {
        EnemyShape(shapes, first: first, second: second, fraction: fraction)
    }

    init(_ library: Library) throws {
        model = try library.model("COC")
        let rig = model.motion
        let parents = [-1, 0, 0, 1, 3, 4, 1, 6, 7, 2, 9, 10, 2, 2, 2, 14, 2, 16, 2, 18, 2, 20, 2, 22, 2, 24]
        guard rig.joints.map(\.parent) == parents, rig.frames == 132,
            rig.stride == 228, rig.scale == 1, rig.translations == 1,
            rig.joints.enumerated().allSatisfy({ index, joint in
                joint.rotation == index - 1 && joint.translation == (index < 3 ? 0 : -1)
            })
        else {
            throw FormatError("Unexpected COC skeleton or animation bank.")
        }
        let map = try library.file("VIN/MAP5_S00.BIN")
        try Self.validate(map)
        tracks = try EnemyTracks(map, at: 0x106dc, frames: rig.frames)
        let bank = try library.file("ANIM/HB_M5S00.ANM")
        let bytes = HeroAnimation.mapBytes(HeroAnimation.footReactions)
        try bank.check(bytes.lowerBound, bytes.count)
        footClips = bank.subdata(in: bytes)
        shapes = map.subdata(in: 0x1091c..<(0x1091c + 30 * 20))
    }

    static func validate(_ map: Data) throws {
        try map.check(0, 0x1091c + 30 * 20)
        guard map.u32(0x1c4) == 0x800d560c, map.u32(0xa2ec) == 0x0c035732,
            map.u32(0xc0b0) == 0x2442ba4c,
            map.u32(0xbb08) == 0x24050035, map.u32(0xbb2c) == 0x0c022732
        else {
            throw FormatError("Unexpected COC dispatch, animation or bite.")
        }
        let remap = map.u32(0x3c) - MapEvent.overlayBase
        let tracks = map.u32(0x38) - MapEvent.overlayBase
        guard remap == 0xfb08, tracks == 0xf918 else { throw FormatError("Unknown MAP5_S00 player table.") }
        for i in 0...1 {
            let item = remap + (7 + i) * 8, link = tracks + (14 + 2 * i) * 16
            let first = 801 + i * 15
            guard map.u8(item) == 90 + 2 * i, map.u8(item + 1) == 91 + 2 * i,
                map.u16(item + 2) == 214 + i, map.u16(item + 4) == first, map.u16(item + 6) == first + 14,
                map.u32(link) == 0x800446e8, map.u32(link + 4) == 90 + 2 * i + ((91 + 2 * i) << 16),
                map.u32(link + 8) == 10 * 4096, map.u16(link + 12) == 65535, map.u16(link + 14) == first,
                map.u32(link + 16) == 0x80044434, map.u32(link + 20) == (91 + 2 * i) * 65537,
                map.u32(link + 24) == 18 * 4096,
                map.u16(link + 28) == first, map.u16(link + 30) == first + 14
            else {
                throw FormatError("Unexpected Creeper damage reaction.")
            }
        }
        // Five arms in Creeper_ControlUpdate. Only the bite calls
        // Combat_AttackPerform, with attack 53 at +0xbb08.
        let targets = [0x5d74, 0x6108, 0x69b4, 0x6fac, 0x71f8]
        for (i, target) in targets.enumerated() {
            let address = 0x800d5d0c + i * 16
            guard map.u32(0x15d0 + i * 4) == address,
                map.u32(address - MapEvent.overlayBase) == 0x0c000000 | ((0x000d0000 + target) >> 2)
            else {
                throw FormatError("Unexpected COC control \(i+1).")
            }
        }
        let first = (MapEvent.overlayBase + 0x1091c) & 0xffff
        for (reference, row) in [
            (0xc13c, 0), (0xc130, 4), (0xc248, 5), (0xc290, 6), (0xc2b8, 7),
            (0xc234, 17), (0xc32c, 18), (0xc27c, 24), (0xc23c, 25), (0xc284, 26),
            (0xc3ec, 27), (0xc180, 28), (0xc3e0, 29),
        ] {
            guard map.u16(reference) == first + row * 20 else {
                throw FormatError("Unexpected COC collision table.")
            }
        }
    }
}
