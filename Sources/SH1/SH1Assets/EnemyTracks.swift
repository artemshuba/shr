import Foundation

/// A motion number selects a blend row followed by its active row.
/// The map owns rates and successors. Runtime changes to those rates
/// are evaluated by the individual controller on the simulation clock.
/// Numbers without a motion are rows that the map leaves empty or that
/// only its scenes play. They are neither read nor checked.
package struct EnemyTracks<Motion: RawRepresentable & CaseIterable & Sendable>: Sendable where Motion.RawValue == Int {
    package struct Track: Sendable {
        package let keys: ClosedRange<Int>
        package let link, rate: Int
        package let next: Motion?
    }

    private let entries: [Int: Track]
    package subscript(_ motion: Motion) -> Track {
        guard let track = entries[motion.rawValue] else {
            preconditionFailure("The decoder reads a row for every motion.")
        }

        return track
    }

    init(_ map: Data, at start: Int, frames: Int) throws {
        let numbers = Motion.allCases.map(\.rawValue)
        try map.check(start, ((numbers.max() ?? 0) + 1) * 32)
        var tracks = [Int: Track]()
        for index in numbers {
            let at = start + index * 32
            let status = index * 2
            let first = map.u16(at + 28), last = map.u16(at + 30)
            let successor = map.u8(at + 22)
            let next = Motion(rawValue: successor / 2)
            let loop = successor == 255
            // SLES-01514 Anim_BlendLinear, Anim_PlayLoop, Anim_PlayOnce.
            guard map.u32(at) == 0x800446e8, map.u32(at + 4) == status + ((status + 1) << 16),
                map.u16(at + 12) == 65535, map.u16(at + 14) == first,
                map.u32(at + 16) == (loop ? 0x8004457c : 0x80044434),
                map.u32(at + 20) == status + 1 + (successor << 16),
                loop || (successor.isMultiple(of: 2) && next != nil),
                first <= last, last < frames
            else {
                throw FormatError("Invalid enemy animation pair \(index).")
            }
            tracks[index] = Track(
                keys: first...last, link: Int(Int32(truncatingIfNeeded: map.u32(at + 8))),
                rate: Int(Int32(truncatingIfNeeded: map.u32(at + 24))), next: loop ? nil : next)
        }
        entries = tracks
    }
}
