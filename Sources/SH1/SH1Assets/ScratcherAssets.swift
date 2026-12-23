import Foundation

package enum ScratcherMotion: Int, CaseIterable, Sendable {
    case wall = 1, water, ceiling
    case overheadStrike, groundStrike, deathBack, deathFront
    case overheadRecoil, groundRecoil, fallingBack, fallingFront
    case downBack, downFront, overheadIdle, groundIdle
    case drop, run, walk, deadBack, deadFront
    case downHitBack, downHitFront, collapse, wallEnd, waterEnd, ceilingEnd
}

/// MAP5_S00 from SLES-01514. Other sewer and script variants have
/// independent overlays. Check the switch targets and both calls into
/// Combat_AttackPerform before using this bank in practice.
package struct ScratcherAssets: Sendable {
    package let model: CharacterModel
    package let tracks: EnemyTracks<ScratcherMotion>
    private let shapes: Data

    package func shape(_ first: Int, _ second: Int, fraction: Int) -> EnemyShape {
        EnemyShape(shapes, first: first, second: second, fraction: fraction)
    }

    init(_ library: Library) throws {
        model = try library.model("SLT")
        let rig = model.motion
        let parents = [-1, 0, 0, 1, 3, 4, 1, 6, 7, 8, 1, 10, 11, 12, 2, 14, 15, 2, 17, 18]
        guard rig.joints.map(\.parent) == parents, rig.frames == 293,
            rig.stride == 174, rig.scale == 8, rig.translations == 1,
            rig.joints.enumerated().allSatisfy({ index, joint in
                joint.rotation == index - 1 && joint.translation == (index < 3 ? 0 : -1)
            })
        else {
            throw FormatError("Unexpected SLT skeleton or animation bank.")
        }
        let map = try library.file("VIN/MAP5_S00.BIN")
        try Self.validate(map)
        tracks = try EnemyTracks(map, at: 0xfbc0, frames: rig.frames)
        shapes = map.subdata(in: 0xff20..<(0xff20 + 99 * 20))
    }

    static func validate(_ map: Data) throws {
        try map.check(0, 0xff20 + 99 * 20)
        // The EUR function at +0x9638 selects 18 starts within the 99
        // records. The shared symbols in the decompilation use US addresses.
        let first = (MapEvent.overlayBase + 0xff20) & 0xffff
        for (reference, row) in [
            (0x9690, 0), (0x9860, 17), (0x9778, 18), (0x97a4, 19),
            (0x9880, 25), (0x96d8, 26), (0x976c, 38), (0x9684, 39),
            (0x98c8, 40), (0x9a98, 62), (0x9920, 63), (0x994c, 64),
            (0x99fc, 69), (0x99f4, 70), (0x9914, 76), (0x99e8, 77),
            (0x9ae8, 78), (0x9af8, 79),
        ] {
            guard map.u16(reference) == first + row * 20 else {
                throw FormatError("Unexpected SLT collision table.")
            }
        }
        let targets = [
            0x21ac, 0x22a4, 0x23cc, 0x29d4, 0x2c94, 0x2e48, 0x3004, 0x373c,
            0x3860, 0x399c, 0x3a74, 0x3c14, 0x3dd0, 0x3f10, 0x4170, 0x2188,
        ]
        guard map.u32(0x13b0) == 0x800d2178 else { throw FormatError("Unexpected SLT dispatch.") }
        for (i, target) in targets.enumerated() {
            let address = 0x800d2080 + i * 16
            guard map.u32(0x13b4 + i * 4) == address,
                map.u32(address - MapEvent.overlayBase) == 0x0c000000 | ((0x000d0000 + target) >> 2)
            else {
                throw FormatError("Unexpected SLT control \(i+1).")
            }
        }
        guard map.u32(0x7828) == 0x2405002c, map.u32(0x784c) == 0x0c022732,
            map.u32(0x9008) == 0x2405002d, map.u32(0x9048) == 0x0c022732
        else {
            throw FormatError("Unexpected SLT attack dispatch.")
        }
    }
}
