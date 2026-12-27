import Foundation

/// The model, motions and collision volumes of a Stalker or a Mumbler, as one
/// map holds them.
package struct StalkerAssets: Sendable {
    /// Offsets in MAP7_S02.BIN.
    private enum Offset {
        /// Stalker_ControlUpdate calls to Stalker_Control_2 through 13.
        static let controls = [
            0x7d98, 0x7da8, 0x7dc8, 0x7dd8, 0x7de8, 0x7df8, 0x7db8, 0x7e08, 0x7e18, 0x7e28, 0x7e38, 0x7e48,
        ]
        /// Harry's animation pairs from status 76 and the table that selects them.
        static let harryPairs = 0x1beb0, harryRows = 0x1c1c0
    }

    private static let shapeCount = 279

    package let map: StalkerMap
    package let model: CharacterModel
    package let tracks: EnemyTracks<StalkerMotion>
    private let shapes: Data
    /// HB_M7S02, Harry's clips for MAP7_S02 from key 676. The hold ends at
    /// key 861. The other maps hold the same clips under other keys.
    package let harryBank: Data

    init(_ library: Library, map: StalkerMap = .map7S02) throws {
        self.map = map
        model = try library.model(map.species.model)
        let rig = model.motion
        let parents = [-1, 0, 0, 2, 2, 4, 5, 2, 7, 8, 1, 10, 11, 1, 13, 14]
        guard rig.joints.map(\.parent) == parents, rig.frames == 507,
            rig.stride == 138, rig.scale == 2, rig.translations == 1,
            rig.joints.enumerated().allSatisfy({ index, joint in
                joint.rotation == index - 1 && joint.translation == (index < 3 ? 0 : -1)
            })
        else {
            throw FormatError("Unexpected \(model.name) skeleton or animation bank.")
        }

        let overlay = try library.file("VIN/\(map.rawValue).BIN")
        (tracks, shapes) = try Self.rows(of: overlay, as: map, frames: rig.frames)

        let hold = map == .map7S02 ? overlay : try library.file("VIN/MAP7_S02.BIN")
        try Self.validateHold(hold)
        harryBank = try library.file("ANIM/HB_M7S02.ANM")
        try harryBank.check(0, (862 - HeroKeys.first) * HeroAnimation.keySize)
    }

    /// The same enemy in another map, with the motions and the volumes of that map's copy.
    init(_ library: Library, _ other: Self, in map: StalkerMap) throws {
        guard map.species == other.map.species else {
            throw FormatError("\(map.rawValue) holds another enemy than \(other.map.rawValue).")
        }

        self.map = map
        model = other.model
        harryBank = other.harryBank
        (tracks, shapes) = try Self.rows(
            of: library.file("VIN/\(map.rawValue).BIN"), as: map, frames: model.motion.frames)
    }

    private static func rows(
        of overlay: Data, as map: StalkerMap, frames: Int
    ) throws -> (tracks: EnemyTracks<StalkerMotion>, shapes: Data) {
        try validate(overlay, as: map)
        let offsets = map.offsets
        return (
            try EnemyTracks(overlay, at: offsets.tracks, frames: frames),
            overlay.subdata(in: offsets.shapes..<(offsets.shapes + shapeCount * 20))
        )
    }

    static func validate(_ overlay: Data, as map: StalkerMap) throws {
        let offsets = map.offsets
        try overlay.check(0, offsets.shapes + shapeCount * 20)
        guard overlay.u32(map.species.updateSlot) == MapEvent.overlayBase + offsets.update,
            overlay.u32(offsets.grab) == 0x24050031, overlay.u32(offsets.swipe) == 0x24050030
        else {
            throw FormatError("Unexpected \(map.rawValue) update, grab or swipe.")
        }

        if map == .map7S02 { try validateCalls(overlay) }
    }

    /// The controls and the collision rows that the code of MAP7_S02 refers to.
    private static func validateCalls(_ map: Data) throws {
        let targets = [
            0x31dc, 0x31e4, 0x3db4, 0x4520, 0x4930, 0x4fd0, 0x50ec, 0x5454, 0x5858, 0x5a24, 0x5a2c, 0x5be4,
        ]
        for (i, (site, target)) in zip(Offset.controls, targets).enumerated() {
            guard map.u32(site) == 0x0c000000 | ((0x000d0000 + target) >> 2) else {
                throw FormatError("Unexpected CLD2 control \(i + 2).")
            }
        }

        // Low halves of the addresses that Stalker_CollisionUpdate loads.
        let first = MapEvent.overlayBase + StalkerMap.map7S02.offsets.shapes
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

    /// Harry's rows for his death and for player states 14, 15, 21 and 22.
    static func validateHold(_ map: Data) throws {
        try map.check(0, Offset.harryRows + 10 * 8)
        guard map.u32(0x38) == MapEvent.overlayBase + Offset.harryPairs,
            map.u32(0x3c) == MapEvent.overlayBase + Offset.harryRows
        else {
            throw FormatError("Unknown MAP7_S02 player table.")
        }

        let rows: [(row: Int, logical: Int, keys: ClosedRange<Int>, link: Int, rate: Int, loops: Bool)] = [
            (1, 202, 678...713, 10, 10, false),
            (6, 235, 790...807, 8, 18, true), (7, 236, 808...825, 8, 18, true),
            (8, 245, 826...843, 8, 18, false), (9, 246, 844...861, 8, 18, false),
        ]
        for (row, logical, keys, linkRate, rate, loops) in rows {
            let status = 76 + 2 * row
            let item = Offset.harryRows + row * 8
            let link = Offset.harryPairs + row * 32, active = link + 16
            let successor = loops ? 0xff : status + 1
            guard map.u8(item) == status, map.u16(item + 2) == logical,
                map.u16(item + 4) == keys.lowerBound, map.u16(item + 6) == keys.upperBound,
                map.u32(link) == 0x800446e8, map.u32(link + 4) == status + ((status + 1) << 16),
                map.u32(link + 8) == linkRate * 4096, map.u16(link + 12) == 65535,
                map.u16(link + 14) == keys.lowerBound,
                map.u32(active) == (loops ? 0x8004457c : 0x80044434),
                map.u32(active + 4) == status + 1 + successor << 16, map.u32(active + 8) == rate * 4096,
                map.u16(active + 12) == keys.lowerBound, map.u16(active + 14) == keys.upperBound
            else {
                throw FormatError("Unexpected leg hold animation pair \(status).")
            }
        }
    }

    package func shape(_ first: Int, _ second: Int, fraction: Int) -> EnemyShape {
        EnemyShape(shapes, first: first, second: second, fraction: fraction)
    }
}
