import Foundation

/// MAP2_S00 uses pairs of Anim_BlendLinear and playback rows. The
/// active row can link to another blend before the control state changes.
package enum GroanerMotion: Int, CaseIterable, Sendable {
    case dieFront = 1, recoilFront, fallFront, stunnedFront
    case dieRight, recoilRight, fallRight, stunnedRight
    case idle, jump
    case dieLeft, recoilLeft, fallLeft, stunnedLeft
    case windup, run, walk
    case downFront, downRight, downLeft
    case flinchFront, flinchRight, flinchLeft

    package struct Track: Sendable {
        package let keys: ClosedRange<Int>
        package let blendRate: Int
        package let rate: Int
        package let next: GroanerMotion?

        fileprivate init(_ keys: ClosedRange<Int>, _ blend: Int, _ rate: Double, _ next: GroanerMotion? = nil) {
            self.keys = keys
            blendRate = blend
            self.rate = Int(rate * 4096)
            self.next = next
        }
    }

    /// The actor supplies the variable run, jump and fall rates. The
    /// three terminal poses retain their second (unplayed) loop key.
    package var track: Track {
        switch self {
        case .dieFront: Track(0...15, 2, 3, .downFront)
        case .recoilFront: Track(19...36, 16, 24.75, .idle)
        case .fallFront: Track(39...77, 16, 0, .stunnedFront)
        case .stunnedFront: Track(78...93, 1, 4)
        case .dieRight: Track(94...110, 2, 3.5, .downRight)
        case .recoilRight: Track(114...130, 16, 24.25, .idle)
        case .fallRight: Track(134...164, 16, 0, .stunnedRight)
        case .stunnedRight: Track(165...190, 1, 6)
        case .idle: Track(191...206, 2, 7)
        case .jump: Track(214...243, 20, 0, .run)
        case .dieLeft: Track(244...264, 2, 3.5, .downLeft)
        case .recoilLeft: Track(268...284, 16, 24.25, .idle)
        case .fallLeft: Track(288...318, 32, 0, .stunnedLeft)
        case .stunnedLeft: Track(319...345, 1, 6)
        case .windup: Track(346...362, 32, 54, .jump)
        case .run: Track(363...370, 16, 0)
        case .walk: Track(371...396, 2, 11.5)
        case .downFront: Track(15...16, 16, 0)
        case .downRight: Track(110...111, 16, 0)
        case .downLeft: Track(264...265, 16, 0)
        case .flinchFront: Track(0...15, 16, 12, .stunnedFront)
        case .flinchRight: Track(94...110, 16, 12, .stunnedRight)
        case .flinchLeft: Track(244...264, 16, 12, .stunnedLeft)
        }
    }

    static func validate(_ map: Data) throws {
        let start = 0x254f8
        try map.check(start, 48 * 16)
        for motion in allCases {
            let t = motion.track
            let status = motion.rawValue * 2
            let p = start + status * 16
            let next = t.next.map { $0.rawValue * 2 } ?? 255
            guard map.u32(p) == 0x800446e8, map.u8(p + 4) == status, map.u8(p + 6) == status + 1,
                  map.u32(p + 8) == t.blendRate * 4096, map.u16(p + 12) == 65535,
                  map.u16(p + 14) == t.keys.lowerBound,
                  map.u32(p + 16) == (t.next == nil ? 0x8004457c : 0x80044434),
                  map.u8(p + 20) == status + 1, map.u8(p + 22) == next,
                  map.u32(p + 24) == t.rate, map.u16(p + 28) == t.keys.lowerBound,
                  map.u16(p + 30) == t.keys.upperBound else {
                throw FormatError("Unexpected Groaner animation pair \(motion.rawValue).")
            }
        }
    }
}
