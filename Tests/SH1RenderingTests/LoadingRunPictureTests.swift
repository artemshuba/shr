import SH1Assets
import SH1Game
import SH1TestSupport
import Testing
@testable import SH1Rendering

/// Pixels of PAL SLES-01514 while a new game loads, at the edges of Harry, two seconds after the start.
@Suite(.needsDisc)
struct LoadingRunPictureTests {
    private struct Checkpoint {
        let x, y: Int
        let color: SIMD3<Int>
    }

    private static let checkpoints: [Checkpoint] = [
        .init(x: 93, y: 48, color: [49, 32, 24]), .init(x: 128, y: 70, color: [41, 32, 24]),
        .init(x: 74, y: 82, color: [41, 16, 16]), .init(x: 111, y: 84, color: [57, 41, 24]),
        .init(x: 94, y: 100, color: [49, 49, 49]), .init(x: 62, y: 108, color: [82, 57, 32]),
        .init(x: 115, y: 109, color: [57, 49, 32]), .init(x: 104, y: 153, color: [32, 41, 41]),
        .init(x: 77, y: 186, color: [41, 41, 41]),
    ]
    /// The original has 32 levels of every color, and drops what is between them.
    private static let tolerance = 14
    /// The chip shows a picture three vertical blanks after it has counted the time for it.
    private static let blanks = 97

    private let hero: CharacterModel

    init() throws { hero = try TestDisc.library().model("HERO") }

    private func painter(
        after blanks: Int, isFine: Bool = false, weapon: Weapon? = nil, style: RunStyle = RunStyle()
    ) throws -> RunPainter {
        let held = try weapon.map { ($0, try TestDisc.combatAssets()[$0].model) }
        var painter = RunPainter(hero: hero, weapon: held, isFine: isFine, style: style), run = LoadingRun()
        for _ in 0..<blanks {
            run.advance(seconds: 1 / 50)
            painter.paint(run, after: 1 / 50)
        }
        return painter
    }

    @Test func harryRuns() throws {
        let picture = try painter(after: Self.blanks).picture
        #expect(picture.width == RunPainter.columns && picture.height == LoadingRun.rows)
        for point in Self.checkpoints {
            let place = (point.y * picture.width + point.x) * 4
            let color = SIMD3((0..<3).map { Int(picture.rgba[place + $0]) }), difference = color &- point.color
            let isClose = max(difference.max(), -difference.min()) <= Self.tolerance
            #expect(isClose, "\(point.x), \(point.y): \(color) for \(point.color)")
        }
    }

    @Test func pictureComesFromBlack() throws {
        func light(_ blanks: Int) throws -> Int {
            try painter(after: blanks).picture.rgba.reduce(0) { $0 + Int($1) }
        }

        let black = RunPainter.columns * LoadingRun.rows * 255
        #expect(try light(1) == black)
        let half = try light(40), full = try light(70)
        #expect(black < half && half < full)
    }

    /// Without the trail, a picture shows the same as one that has none before it. The last one still goes away slowly.
    @Test(arguments: [false, true]) func trailCanBeLeftOut(isFine: Bool) throws {
        var style = RunStyle()
        style.hasTrail = false
        let clean = try painter(after: Self.blanks, isFine: isFine, style: style)

        var run = LoadingRun(), single = RunPainter(hero: hero, weapon: nil, isFine: isFine)
        for _ in 0..<Self.blanks { run.advance(seconds: 1 / 50) }
        single.paint(run, after: 1 / 50)
        let trailing = try painter(after: Self.blanks, isFine: isFine)
        #expect(clean.picture.rgba == single.picture.rgba && clean.picture.rgba != trailing.picture.rgba)
        #expect(clean.farewell.count >= 10)
    }

    /// The last picture loses a level at a time, down to black.
    @Test(arguments: [false, true]) func lastPictureGoesAway(isFine: Bool) throws {
        let farewell = try painter(after: Self.blanks, isFine: isFine).farewell
        let lights = farewell.map { picture in picture.rgba.reduce(0) { $0 + Int($1) } }
        let isFalling = zip(lights, lights.dropFirst()).allSatisfy { $0 > $1 }
        #expect((10...31).contains(farewell.count) && isFalling)
        #expect(lights.last == farewell.last.map { $0.width * $0.height * 255 })
    }

    /// Harry has the weapon of a saved game in his hand, and all of it is in the part that is drawn.
    @Test(arguments: Weapon.allCases) func weaponIsInTheRun(_ weapon: Weapon) throws {
        let picture = try painter(after: 60, weapon: weapon).picture, other = try painter(after: 60).picture
        #expect(picture.rgba != other.rgba)
        for column in [0, picture.width - 1] {
            let isBlack = (0..<picture.height).allSatisfy { row in
                picture.rgba[((row * picture.width + column) * 4)..<((row * picture.width + column) * 4 + 3)]
                    .allSatisfy { $0 == 0 }
            }
            #expect(isBlack)
        }
    }
}
