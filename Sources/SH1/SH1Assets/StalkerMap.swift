/// A PAL overlay with its own copy of the Stalker's code. MAP7_S02 spawns
/// Stalkers, the others Mumblers, which also replace the Grey Children there.
/// Apart from the values below all copies hold the same instructions.
package enum StalkerMap: String, CaseIterable, Sendable {
    /// The prologue. European discs replace its Grey Children with Mumblers.
    case map0S00 = "MAP0_S00"
    case map1S00 = "MAP1_S00"
    case map1S01 = "MAP1_S01"
    case map1S02 = "MAP1_S02"
    case map1S03 = "MAP1_S03"
    case map6S03 = "MAP6_S03"
    case map6S04 = "MAP6_S04"
    case map7S02 = "MAP7_S02"

    package enum Species: Sendable {
        case stalker, mumbler
    }

    /// Where the overlay keeps what the decoder reads or checks.
    struct Offsets {
        /// Stalker_Update.
        let update: Int
        /// The attack argument of both Combat_AttackPerform calls.
        let grab, swipe: Int
        let tracks, shapes: Int
    }

    package var species: Species { self == .map7S02 ? .stalker : .mumbler }

    /// The first two maps of the school. Their Mumblers see less far while Harry's flashlight is on.
    package var shortSighted: Bool { self == .map1S00 || self == .map1S01 }

    /// The body stays and bleeds. In MAP7_S02 it fades away.
    package var keepsBody: Bool { self != .map7S02 }

    /// Half as much health again on every difficulty but Easy.
    package var toughened: Bool { self == .map6S03 }

    /// CharaFlag_NoRadioStatic, which only this copy of Stalker_Init sets.
    package var isSilentOnRadio: Bool { self == .map6S03 }

    var offsets: Offsets {
        switch self {
        case .map0S00: Offsets(update: 0x990c, grab: 0xc3a8, swipe: 0xd7f8, tracks: 0x13fac, shapes: 0x145ac)
        case .map1S00: Offsets(update: 0x8ee8, grab: 0xbb24, swipe: 0xcf74, tracks: 0x11a38, shapes: 0x12038)
        case .map1S01: Offsets(update: 0x8488, grab: 0xb0c4, swipe: 0xc514, tracks: 0x116f4, shapes: 0x11cf4)
        case .map1S02: Offsets(update: 0x9310, grab: 0xbf4c, swipe: 0xd39c, tracks: 0x15b34, shapes: 0x16134)
        case .map1S03: Offsets(update: 0x9774, grab: 0xc3b0, swipe: 0xd800, tracks: 0x15d60, shapes: 0x16360)
        case .map6S03: Offsets(update: 0x5a0c, grab: 0x8690, swipe: 0x9ae0, tracks: 0x10034, shapes: 0x10634)
        case .map6S04: Offsets(update: 0x9ef0, grab: 0xcb2c, swipe: 0xdf7c, tracks: 0x1f4d8, shapes: 0x1fad8)
        case .map7S02: Offsets(update: 0x6e80, grab: 0x9abc, swipe: 0xaf5c, tracks: 0x1c2bc, shapes: 0x1c8bc)
        }
    }
}

extension StalkerMap.Species {
    /// Both use CLD2's animation bank.
    var model: String { self == .stalker ? "CLD2" : "CLD4" }

    /// The enemy's pointer in the overlay's list of update functions, by character ID 7 or 9.
    var updateSlot: Int { self == .stalker ? 0x1b4 : 0x1bc }
}
