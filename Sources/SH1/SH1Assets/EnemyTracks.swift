import Foundation

/// A motion number selects a blend row followed by its active row.
/// The map owns rates and successors. Runtime changes to those rates
/// are evaluated by the individual controller on the simulation clock.
/// Numbers without a motion are rows that the map leaves empty or that
/// only its scenes play. They are neither read nor checked.
package struct EnemyTracks<Motion: RawRepresentable & CaseIterable & Sendable>: Sendable where Motion.RawValue == Int {
    package struct Track: Sendable {
        package let keys: ClosedRange<Int>
        /// The key that the blend leads to. A motion that runs backward starts at its last one.
        package let entry: Int
        package let link, rate: Int
        package let next: Motion?
        /// The motion plays once and stays on its last pose.
        package let stays: Bool
        /// The function of the map that has the rate, which is 0 here then.
        let rateFunction: Int?

        package var loops: Bool { next == nil && !stays }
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
            let first = map.u16(at + 28), last = map.u16(at + 30), entry = map.u16(at + 14)
            let successor = map.u8(at + 22)
            let next = Motion(rawValue: successor / 2)
            let loop = successor == 255, stays = successor == status + 1
            let isComputed = map.u8(at + 21) == 1
            // SLES-01514 Anim_BlendLinear, Anim_PlayLoop, Anim_PlayOnce.
            guard map.u32(at) == 0x800446e8, map.u32(at + 4) == status + ((status + 1) << 16),
                map.u16(at + 12) == 65535, stays ? (first...last).contains(entry) : entry == first,
                map.u32(at + 16) == (loop ? 0x8004457c : 0x80044434),
                map.u32(at + 20) == status + 1 + (isComputed ? 256 : 0) + (successor << 16),
                loop || stays || (successor.isMultiple(of: 2) && next != nil),
                first <= last, last < frames
            else {
                throw FormatError("Invalid enemy animation pair \(index).")
            }
            tracks[index] = Track(
                keys: first...last, entry: entry, link: map.i32(at + 8), rate: isComputed ? 0 : map.i32(at + 24),
                next: loop || stays ? nil : next, stays: stays, rateFunction: isComputed ? map.u32(at + 24) : nil)
        }
        entries = tracks
    }
}
