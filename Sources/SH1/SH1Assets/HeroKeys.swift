import Foundation

/// Harry's keys that only one map has. They continue the numbering of HB_BASE and carry no header.
public struct HeroKeys: Sendable {
    /// The number of the first key of every map.
    package static let first = 676

    package let bank: Data
    /// Whether his reactions to a blow have the same numbers here as in the opening. Other maps count them differently.
    package let hasUsualReactions: Bool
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
        hasUsualReactions = true
    }

    /// All the keys of a map whose functions direct Harry. Nil for a map that has none of its own.
    init?(bank: Data) {
        let count = bank.count / HeroAnimation.keySize
        guard count > 0 else { return nil }

        self.bank = bank
        story = [Self.first...Self.first + count - 1]
        hasUsualReactions = false
    }

    func contains(_ frame: Int) -> Bool { story.contains { $0.contains(frame) } }
}

extension Library {
    /// GameFs_PlayerMapAnimLoad
    func heroKeys(of map: MapName) throws -> HeroKeys? {
        let path = "ANIM/HB_M\(map.chapter)S\(map.section < 10 ? "0" : "")\(map.section).ANM"
        return HeroKeys(bank: try file(path))
    }
}
