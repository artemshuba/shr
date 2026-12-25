import Foundation
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// A leg of the way through the whole story: what Harry has at its start, and what he does then.
///
/// The first line of a file holds the map, the place, the flags and the items, each of the others the map, what he does,
/// the place that he does it from, and where he looks.
struct StoryRoute {
    struct Step: CustomStringConvertible {
        enum Action: Equatable {
            /// A row of the map, and the button of the lift that it shows.
            case row(Int, button: Int?)
            case walk
            /// All the way up or down the winding stairs of the lighthouse.
            case climb
        }

        let map: Location
        let action: Action
        let place: SIMD2<Float>
        let yaw: Float

        var description: String { "\(map.title): \(action) at \(place.x), \(place.y)" }
    }

    /// The legs in the order of the story.
    static let names = (1...11).map { $0 < 10 ? "0\($0)" : "\($0)" }
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Route")
    private static let separator: Character = "|"

    let start: Location
    let place: SIMD2<Float>
    let flags: Set<Int>
    let items: [Int]
    let steps: [Step]

    init(_ name: String) throws {
        try self.init(text: String(contentsOf: Self.folder.appending(path: name + ".txt"), encoding: .utf8))
    }

    init(text: String) throws {
        let lines = text.split(separator: "\n")
        let head = try Self.columns(#require(lines.first), count: 4)
        start = try Self.location(head[0])
        place = try Self.place(head[1])
        flags = Set(Self.numbers(head[2]))
        items = Self.numbers(head[3])
        steps = try lines.dropFirst().map(Self.step)
    }

    private static func step(_ line: Substring) throws -> Step {
        let columns = try columns(line, count: 4), words = columns[1].split(separator: " ")
        let numbers = words.dropFirst().compactMap { Int($0) }
        let action: Step.Action =
            switch words.first {
            case "walk": .walk
            case "climb": .climb
            default: .row(try #require(numbers.first), button: numbers.dropFirst().first)
            }

        return Step(
            map: try location(columns[0]), action: action, place: try place(columns[2]),
            yaw: try #require(Float(columns[3])))
    }

    private static func columns(_ line: Substring, count: Int) throws -> [Substring] {
        let columns = line.split(separator: separator, omittingEmptySubsequences: false)
        try #require(columns.count == count)
        return columns
    }

    private static func numbers(_ text: Substring) -> [Int] { text.split(separator: ",").compactMap { Int($0) } }

    /// A map by its chapter and its section, as in "1_0".
    private static func location(_ text: Substring) throws -> Location {
        let name = text.split(separator: "_").compactMap { Int($0) }
        try #require(name.count == 2)
        return Location(MapName(name[0], name[1]))
    }

    private static func place(_ text: Substring) throws -> SIMD2<Float> {
        let place = text.split(separator: ",").compactMap { Float($0) }
        try #require(place.count == 2)
        return SIMD2(place[0], place[1])
    }
}
