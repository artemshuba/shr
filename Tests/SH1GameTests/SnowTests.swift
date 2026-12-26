import Foundation
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// New flakes of heavy snow per picture.
private let newFlakes = StreetWeather().snowSpawns
private let still = CameraPose(position: [0, 2, 0], yaw: 0, pitch: 0)

// Particle_Spawn and Particle_MovementUpdate. A flake starts at 6 m with speed 100 and gains one unit per picture on
// average, so 2 × (100 + n) summed over n reaches 24576 after 86 pictures. The draws move that by a few.
@Test func snowflakesTakeThreeSecondsToFall() {
    var field = SnowField()
    let weather = StreetWeather()
    field.step(weather, camera: still) { _ in 0 }
    #expect(field.flakes.isEmpty)
    field.step(weather, camera: still) { _ in 0 }
    #expect(field.flakes.count == newFlakes)
    #expect(field.flakes.allSatisfy { $0.point.y == 6 && $0.brightness == 1 })

    // The first flakes keep the front of the buffer.
    var landings = [Int](repeating: 0, count: newFlakes)
    for picture in 1...110 {
        for (index, flake) in field.flakes.prefix(landings.count).enumerated()
        where flake.brightness < 1 && landings[index] == 0 {
            landings[index] = picture
        }
        field.step(weather, camera: still) { _ in 0 }
    }
    #expect(landings.allSatisfy { (76...98).contains($0) })
    let mean = Double(landings.reduce(0, +)) / Double(landings.count)
    #expect(abs(mean - 87) < 4)
}

/// Independent C runs of Particle_Spawn, Particle_MovementUpdate, sharedFunc_800CFFF8_0_s00 and the loop of
/// WeatherParticle_Update at ae9ba34f, MAP0_S00: seed 1514, delta time 136, header byte 0x1b of 2, no wind. The floor is
/// at 0 and at 0.75 m below it beyond X 1.
/// Each row has X, Z, Y and the state step in the original's Q12 units, where 1 is the air.
@Test func snowflakesMatchTheOriginal() {
    let checkpoints: [(picture: Int, count: Int, flakes: [SIMD4<Int>])] = [
        (
            60, 183,
            [
                [8284, 4076, -8184, 1],
                [10140, 10405, -7392, 1],
                [-4577, 11456, -9312, 1],
                [1640, 12111, -10084, 1],
            ]
        ),
        (
            90, 273,
            [
                [-8180, 23848, 0, 9],
                [3928, 15897, 0, 3],
                [727, 10604, 0, 4],
                [296, 7399, -424, 1],
            ]
        ),
        (
            190, 296,
            [
                [596, 10371, -3988, 1],
                [1019, 25544, -5588, 1],
                [-10343, 20205, -6440, 1],
                [3621, 23329, -6868, 1],
            ]
        ),
    ]
    var field = SnowField(), pictures = 0
    for checkpoint in checkpoints {
        // The field shows the last picture but one.
        while pictures < checkpoint.picture + 2 {
            field.step(StreetWeather(), camera: still) { $0.x > 1 ? -0.75 : 0 }
            pictures += 1
        }

        let flakes = field.flakes
        #expect(flakes.count == checkpoint.count)
        for (flake, expected) in zip(flakes, checkpoint.flakes) {
            let point = flake.point * 4096
            #expect(
                SIMD3(point.x, -point.z, -point.y) == SIMD3(Float(expected.x), Float(expected.y), Float(expected.z)))
            #expect(flake.brightness == (expected.w == 1 ? 1 : 1 - Float(expected.w) / 32))
        }
    }
}

/// Particle_Spawn has a reach of 8 m in MAP7_S03. The snow falls on all sides of the middle, moves with the ground, and
/// hides whatever is behind it after 7 seconds, `D_800F23D4`.
@Test func snowOfTheEscapeCoversItsWholeArea() {
    var field = SnowField(stream: .escape)
    let middle = WeatherView(still).center, seconds = 1.0 / 60
    func advance() {
        field.advance(seconds: seconds, weather: StreetWeather(), camera: still) { _ in 0 }
    }
    advance()
    let offsets = field.flakes.map { SIMD2($0.point.x, $0.point.z) - middle }
    #expect(offsets.count > 275 && offsets.allSatisfy { abs($0.x) + abs($0.y) <= 8.1 })
    for side in [SIMD2<Float>(1, 0), [-1, 0], [0, 1], [0, -1]] {
        // The remainder of a 15-bit draw favors small numbers, so the original's halves are not quite the same either.
        let share = Float(offsets.filter { simd_dot($0, side) > 0 }.count) / Float(offsets.count)
        #expect(share > 0.25, "\(side) \(share)")
    }

    #expect(field.cover == nil)
    for _ in 0..<421 { advance() }
    #expect(field.cover == 2)
}

// sharedFunc_800CFFF8_0_s00 and the color of Particle_SnowDraw: steps 2 to 30 of 32.
@Test func snowflakesRestOnTheGroundAndFade() {
    // A curb of 15 cm beside the road.
    func ground(_ place: SIMD2<Float>) -> Float { place.x > 0 ? 0.15 : 0 }
    var field = SnowField()
    let weather = StreetWeather()
    for _ in 0..<150 { field.step(weather, camera: still, floor: ground) }

    let flakes = field.flakes, resting = flakes.filter { $0.brightness < 1 }
    #expect(flakes.count > 275 && flakes.count <= StreetWeather.particleCount)
    // 29 of about 116 pictures.
    #expect(resting.count > flakes.count / 6 && resting.count < flakes.count / 3)
    #expect(resting.allSatisfy { abs($0.point.y - ground([$0.point.x, $0.point.z])) < 0.001 })
    #expect(resting.contains { $0.point.x > 0 } && resting.contains { $0.point.x < 0 })
    #expect(flakes.allSatisfy { $0.point.y >= ground([$0.point.x, $0.point.z]) - 0.001 || $0.brightness == 1 })

    // A few pictures bring no landing, but within two seconds every step is there.
    var steps = Set<Int>()
    for _ in 0..<60 {
        steps.formUnion(field.flakes.filter { $0.brightness < 1 }.map { Int(($0.brightness * 32).rounded()) })
        field.step(weather, camera: still, floor: ground)
    }
    #expect(steps == Set(2...30))

    // One flake stays in its place until it is gone. At the edge of the area it would be gone at once.
    let view = WeatherView(still)
    var landed: SnowFlake?
    for _ in 0..<30 where landed == nil {
        field.step(weather, camera: still, floor: ground)
        landed = field.flakes.first {
            $0.brightness * 32 == 30 && !view.isOutside([$0.point.x, $0.point.z], reach: field.reach - 1)
        }
    }
    guard let first = landed else {
        Issue.record("No flake has just landed.")
        return
    }

    for step in 3...31 {
        field.step(weather, camera: still, floor: ground)
        let same = field.flakes.first { $0.point == first.point }
        #expect(same?.brightness == (step < 31 ? 1 - Float(step) / 32 : nil))
    }
}

// Flakes stay in the world while the camera moves. A cut scatters those that are out of reach.
@Test func snowfallFollowsTheCamera() {
    let weather = StreetWeather()
    var field = SnowField(), camera = still
    for _ in 0..<150 { field.step(weather, camera: camera) { _ in 0 } }
    let resting = Set(field.flakes.filter { (0.5..<0.9).contains($0.brightness) }.map(\.point))
    camera.position.x += 0.1
    for _ in 0..<2 { field.step(weather, camera: camera) { _ in 0 } }
    let kept = resting.intersection(field.flakes.map(\.point))
    #expect(!resting.isEmpty && kept.count > resting.count * 9 / 10)

    camera.position = [100, 2, 50]
    for _ in 0..<2 { field.step(weather, camera: camera) { _ in 0 } }
    #expect(field.flakes.count > 150)
    #expect(
        field.flakes.allSatisfy {
            abs($0.point.x - 100) + abs($0.point.z - 47) <= Float(field.reach) + 0.001
        })
}

// WeatherParticle_SnowInit fills the air before the first picture. Afterwards the picture rate does not matter.
@Test func snowfallIsThereFromTheStart() {
    func field(hz: Int) -> SnowField {
        var field = SnowField()
        for _ in 0..<hz { field.advance(seconds: 1 / Double(hz), weather: StreetWeather(), camera: still) { _ in 0 } }
        return field
    }

    var first = SnowField()
    first.advance(seconds: 0.001, weather: StreetWeather(), camera: still) { _ in 0 }
    #expect(first.flakes.count > 275 && first.flakes.contains { $0.brightness < 1 })

    let slow = field(hz: 32).flakes, fast = field(hz: 128).flakes
    #expect(slow == fast)

    // Between two pictures a flake moves on by part of the way.
    var later = first
    later.advance(seconds: 0.016, weather: StreetWeather(), camera: still) { _ in 0 }
    let pairs = zip(first.flakes, later.flakes).filter { $0.brightness == 1 && $1.brightness == 1 }
    #expect(pairs.count > 125 && pairs.allSatisfy { $1.point.y < $0.point.y && $0.point.y - $1.point.y < 0.06 })
}

/// Wind carries the flakes in the air, each a little differently, and leaves those on the ground alone. The fall, the
/// number of flakes and how they fill the area stay as they are.
@Test func windCarriesTheSnow() {
    let weather = StreetWeather(), wind: AirFlow = { _ in [1.5, 0] }
    var calm = SnowField(), windy = SnowField()
    for _ in 0..<2 {
        calm.step(weather, camera: still) { _ in 0 }
        windy.step(weather, camera: still, wind: wind) { _ in 0 }
    }
    // One second later. The flakes of the first pictures are still in the air, and nearly all of them inside the area.
    for _ in 0..<30 {
        calm.step(weather, camera: still) { _ in 0 }
        windy.step(weather, camera: still, wind: wind) { _ in 0 }
    }
    let ways = zip(windy.flakes, calm.flakes).prefix(4 * newFlakes).map { $0.point - $1.point }
    #expect(ways.allSatisfy { $0.y == 0 })
    let carried = ways.map(\.x).filter { (1.4...3.2).contains($0) }.sorted()
    #expect(carried.count >= 8 && (carried.last ?? 0) - (carried.first ?? 0) > 0.4, "\(ways)")

    for _ in 0..<300 {
        calm.step(weather, camera: still) { _ in 0 }
        windy.step(weather, camera: still, wind: wind) { _ in 0 }
    }
    #expect(abs(windy.flakes.count - calm.flakes.count) < 15)
    let middle = WeatherView(still).center, flakes = windy.flakes
    let upwind = flakes.count { $0.point.x < middle.x }
    #expect((0.4...0.6).contains(Double(upwind) / Double(flakes.count)), "\(upwind) of \(flakes.count)")

    let resting = Set(flakes.filter { $0.point.y == 0 && $0.brightness < 0.9 }.map(\.point))
    windy.step(weather, camera: still, wind: wind) { _ in 0 }
    let still = Set(windy.flakes.filter { $0.point.y == 0 && $0.brightness < 0.9 }.map(\.point))
    #expect(resting.count > 25 && Double(resting.intersection(still).count) > 0.9 * Double(resting.count))
}

// The change to rain takes the flakes from the end of the buffer.
@Test func snowThinsOutAsTheRainStarts() {
    var weather = StreetWeather(), field = SnowField()
    for _ in 0..<150 { field.step(weather, camera: still) { _ in 0 } }
    weather.startRain()
    weather.advance(raw: 34954)
    #expect(weather.flakes == 86)
    for _ in 0..<150 { field.step(weather, camera: still) { _ in 0 } }
    #expect(field.flakes.count <= 86 && field.flakes.count > 80)

    weather.advance(raw: 34954)
    for _ in 0..<2 { field.step(weather, camera: still) { _ in 0 } }
    #expect(weather.flakes == 0 && field.flakes.isEmpty)
}

/// On the opening street the flakes lie on the road and the sidewalks. The town has the same weather.
@Test(.needsDisc)
func snowLiesOnTheStreet() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    var world = World(map: map, combatAssets: try TestDisc.combatAssets())
    #expect(world.snowflakes.isEmpty)
    world.advance(seconds: 1.0 / 60, controls: [], running: false)

    let collision = TownCollision(map: map)
    let resting = world.snowflakes.filter { $0.brightness < 0.93 }
    #expect(resting.count > 35)
    #expect(
        resting.allSatisfy { flake in
            guard let ground = collision.ground([flake.point.x, flake.point.z]) else { return true }
            return abs(flake.point.y - ground) < 0.001
        })

    var town = World(map: try TestDisc.map(.town, loadStory: false))
    town.advance(seconds: 1.0 / 60, controls: [], running: false)
    #expect(town.snowflakes.count > 250)
}

/// Particle_BoundaryClamp keeps the snow of the café in front of its windows.
@Test(.needsDisc)
func snowStaysOutsideTheCafe() throws {
    var cafe = World(map: try TestDisc.map(.cafe, loadStory: false))
    cafe.advance(seconds: 1.0 / 60, controls: [], running: false)
    #expect(cafe.hasSnow && cafe.snowflakes.count > 250)
    #expect(cafe.snowflakes.allSatisfy { $0.point.x <= -0.3 })
}

/// A wall mirrors the flakes behind it instead of removing them.
@Test func snowTurnsBackAtAWall() {
    var walls = SnowWalls()
    walls.enter(0, of: .cafe)
    var open = SnowField(), walled = SnowField(walls: walls)
    for _ in 0..<30 {
        open.step(StreetWeather(), camera: still) { _ in 0 }
        walled.step(StreetWeather(), camera: still) { _ in 0 }
    }
    #expect(walled.flakes.count == open.flakes.count && open.flakes.contains { $0.point.x > 0 })
    #expect(walled.flakes.allSatisfy { $0.point.x <= -0.3 })
}

/// WeatherParticle_Update of MAP2_S00 by an isolated reading of its corners: inside, outside and under a roof.
@Test(arguments: [
    // The phone box in room 7, which has three walls. The last one sends the flakes north.
    (room: 7, harry: SIMD2(-44.0, -8.0), flake: SIMD3(-44.0, -2, -12.0), shown: SIMD2(-44.0, -10.4)),
    (room: 7, harry: SIMD2(-44.0, -8.0), flake: SIMD3(-46.0, -2, -12.0), shown: SIMD2(-46.0, -12.0)),
    // The garage of room 3, whose wall leans back below 4.5 metres.
    (room: 3, harry: SIMD2(5.0, 205.0), flake: SIMD3(5.0, -5, 212.0), shown: SIMD2(5.0, 210.0)),
    (room: 3, harry: SIMD2(5.0, 205.0), flake: SIMD3(5.0, 0, 212.0), shown: SIMD2(5.0, 212.0)),
    (room: 3, harry: SIMD2(5.0, 195.0), flake: SIMD3(5.0, -5, 212.0), shown: SIMD2(5.0, 212.0)),
])
func snowKeepsOutOfTheTownHouses(
    _ sample: (room: Int, harry: SIMD2<Double>, flake: SIMD3<Double>, shown: SIMD2<Double>)
) {
    var walls = SnowWalls()
    walls.enter(sample.room, of: .town)
    let harry = SIMD3<Int>(SIMD3(sample.harry.x, 0, sample.harry.y) * 4096)
    walls.follow(harry, in: sample.room, of: .town)
    let flake = SIMD3<Int>(sample.flake * 4096)
    let shown = SIMD2<Double>(walls.place(of: [flake.x, flake.z], height: flake.y)) / 4096
    #expect(simd_distance(shown, sample.shown) < 0.001)
}
