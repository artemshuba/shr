import Foundation

/// CLD2 in MAP7_S02, the PAL overlay whose enemy group is the Stalker
/// itself. Mumblers share the code and the animation bank.
package struct StalkerAssets: Sendable {
    /// Offsets in MAP7_S02.BIN.
    private enum Offset {
        static let update = 0x1b4
        static let tracks = 0x1c2bc
        static let shapes = 0x1c8bc
        /// Stalker_ControlUpdate calls to Stalker_Control_2 through 13.
        static let controls = [
            0x7d98, 0x7da8, 0x7dc8, 0x7dd8, 0x7de8, 0x7df8, 0x7db8, 0x7e08, 0x7e18, 0x7e28, 0x7e38, 0x7e48,
        ]
        /// The attack argument of both Combat_AttackPerform calls.
        static let grab = 0x9abc, swipe = 0xaf5c
    }

    private static let shapeCount = 279

    package let model: CharacterModel
    package let tracks: EnemyTracks<StalkerMotion>
    private let shapes: Data

    init(_ library: Library) throws {
        model = try library.model("CLD2")
        let rig = model.motion
        let parents = [-1, 0, 0, 2, 2, 4, 5, 2, 7, 8, 1, 10, 11, 1, 13, 14]
        guard rig.joints.map(\.parent) == parents, rig.frames == 507,
            rig.stride == 138, rig.scale == 2, rig.translations == 1,
            rig.joints.enumerated().allSatisfy({ index, joint in
                joint.rotation == index - 1 && joint.translation == (index < 3 ? 0 : -1)
            })
        else {
            throw FormatError("Unexpected CLD2 skeleton or animation bank.")
        }

        let map = try library.file("VIN/MAP7_S02.BIN")
        try Self.validate(map)
        tracks = try EnemyTracks(map, at: Offset.tracks, frames: rig.frames)
        shapes = map.subdata(in: Offset.shapes..<(Offset.shapes + Self.shapeCount * 20))
    }

    static func validate(_ map: Data) throws {
        try map.check(0, Offset.shapes + shapeCount * 20)
        guard map.u32(Offset.update) == 0x800d21f0,
            map.u32(Offset.grab) == 0x24050031, map.u32(Offset.swipe) == 0x24050030
        else {
            throw FormatError("Unexpected CLD2 update, grab or swipe.")
        }

        let targets = [
            0x31dc, 0x31e4, 0x3db4, 0x4520, 0x4930, 0x4fd0, 0x50ec, 0x5454, 0x5858, 0x5a24, 0x5a2c, 0x5be4,
        ]
        for (i, (site, target)) in zip(Offset.controls, targets).enumerated() {
            guard map.u32(site) == 0x0c000000 | ((0x000d0000 + target) >> 2) else {
                throw FormatError("Unexpected CLD2 control \(i + 2).")
            }
        }

        // Low halves of the addresses that Stalker_CollisionUpdate loads.
        let first = MapEvent.overlayBase + Offset.shapes
        for (site, row) in [
            (0xb284, 0), (0xb2b8, 1), (0xb3a8, 10), (0xb444, 17), (0xb548, 24), (0xb584, 40),
            (0xb6ac, 45), (0xb5e0, 56), (0xb634, 67), (0xb778, 80), (0xb2ac, 91), (0xb39c, 92),
            (0xb438, 93), (0xb7b8, 94), (0xb804, 110), (0xb94c, 126), (0xb3e0, 168), (0xb47c, 197),
            (0xb9e0, 215), (0xba44, 218), (0xbaa4, 230), (0xbb08, 235), (0xbb88, 238), (0xbbb0, 240),
            (0xb80c, 249),
        ] {
            guard map.u16(site) == (first + row * 20) & 0xffff else {
                throw FormatError("Unexpected CLD2 collision table.")
            }
        }
    }

    package func shape(_ first: Int, _ second: Int, fraction: Int) -> EnemyShape {
        EnemyShape(shapes, first: first, second: second, fraction: fraction)
    }
}
