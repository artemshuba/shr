import Foundation

/// Harry's keys that only one map has. They continue the numbering of HB_BASE and carry no header.
public struct HeroKeys: Sendable {
    /// The number of the first key of every map.
    package static let first = 676

    package let bank: Data
    /// The keys that the story of the map plays. Weapons in his hands may use the same numbers for keys of their own.
    private let story: [ClosedRange<Int>]

    /// - Parameter story: In ascending order.
    init(bank: Data, story: [ClosedRange<Int>]) throws {
        guard let last = story.last?.upperBound, let first = story.first?.lowerBound, first >= Self.first else {
            throw FormatError("Invalid story keys.")
        }

        try bank.check(0, (last - Self.first + 1) * HeroAnimation.keySize)
        self.bank = bank
        self.story = story
    }

    func contains(_ frame: Int) -> Bool { story.contains { $0.contains(frame) } }
}
