import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private struct DarkAlley {
    let path: DarknessPath
    var events = EventDispatcher([])
    var darkness = Darkness()

    init() throws {
        path = try #require(try TestDisc.map(.opening).opening).darknessPath
        events.setFlag(13)
    }

    /// Q12 percent after one update.
    @discardableResult
    mutating func update(_ point: SIMD2<Float>, raw: Int = 34, pace: Darkness.Pace = .gameplay) -> Darkness.Cue? {
        darkness.update(raw: raw, pace: pace, at: point, path: path, events: &events)
    }
}

// func_8005C478 and func_800DCDA8 evaluated in Python over the PAL table, in percent.
@Test(.needsDisc)
func darknessFollowsTheAlley() throws {
    var alley = try DarkAlley()
    #expect(alley.update([-96.4, -247]) == .begins && alley.darkness.progress == 0)
    let expected: [(SIMD2<Float>, Double)] = [
        ([-91, -237], 9.3079), ([-91, -231], 18.6157), ([-97, -229], 29.6509), ([-105, -227.5], 43.7826),
        ([-110, -224.7], 50), ([-92, -245.5], 0),
    ]
    for (point, percent) in expected {
        #expect(alley.update(point) == nil)
        #expect(abs(Double(alley.darkness.progress) / 4096 - percent) < 0.01, "At \(point)")
    }
    #expect(alley.events.flags == [13] && alley.darkness.weight == 0)
}

@Test(.needsDisc)
func darknessWaitsForTheGate() throws {
    var alley = try DarkAlley()
    alley.events = EventDispatcher([])
    #expect(alley.update([-109, -227]) == nil && alley.darkness.progress == 0)
}

@Test(.needsDisc)
func darknessFallsInTheCourtyard() throws {
    var alley = try DarkAlley()
    alley.update([-109, -227])
    alley.events.setFlag(14)
    #expect(alley.update([-270, -255.6]) == .deepens && alley.events.flags.contains(18))
    #expect(abs(Double(alley.darkness.progress) / 4096 - 68) < 0.01)

    // Walking back changes nothing, and a callback stops the way from counting.
    alley.update([-270, -256])
    alley.update([-270, -255.1], pace: .callback)
    #expect(abs(Double(alley.darkness.progress) / 4096 - 68) < 0.01 && !alley.events.flags.contains(15))
    alley.update([-270, -255.1])
    #expect(!alley.events.flags.contains(15))
    alley.update([-270, -254.9])
    #expect(alley.darkness.progress == 80 << 12 && alley.events.flags.contains(15))

    // From here nine percent pass each second, in a callback as well.
    alley.update([-260, -240], raw: 4096, pace: .callback)
    #expect(alley.darkness.progress == 89 << 12)
    alley.update([-190, -224.8], raw: 4551)
    #expect(!alley.events.flags.contains(16))
    alley.update([-190, -224.8], raw: 456)
    #expect(alley.events.flags.contains(16) && alley.darkness.weight == 1)

    let last = alley.darkness.progress
    alley.update([-190, -224.8], raw: 4096)
    #expect(alley.darkness.progress == last)
}

@Test func snowTurnsIntoRain() {
    var weather = StreetWeather()
    weather.advance(raw: 40960)
    #expect(weather == StreetWeather() && weather.rainAttenuation == nil)

    weather.startRain()
    weather.advance(raw: 0)
    #expect(weather.drops == 0 && weather.flakes == 300)
    // 256 of 512 pictures. Both sines are -2896 there, and 150 - 107 particles come twice.
    weather.advance(raw: 34954)
    #expect(weather.drops == 86 && weather.flakes == 86 && weather.splashShift == 3)
    weather.advance(raw: 34954)
    #expect(weather.drops == 300 && weather.flakes == 0 && weather.splashShift == 4)
    // The drops of 264 more pictures bring the sum to 135000.
    weather.advance(raw: 40960)
    #expect(weather.splashShift == 5)
    weather.advance(raw: 40960)
    // 285 of 300 drops count: 254 - 285 / 4, then 127 - 127 × 183 / 255.
    #expect(weather.rainAttenuation == 183 && CombatMix(attenuation: 183).left == 36)
}

// Particle_SoundUpdate starts the loop at full volume and sets its level from the next picture on.
@Test func rainStartsAtFullVolume() {
    var weather = StreetWeather(), levels = [Int]()
    weather.startRain()
    weather.advance(raw: 35_000) { weather in
        if let level = weather.rainAttenuation, level != levels.last { levels.append(level) }
    }
    #expect(levels.prefix(4) == [0, 251, 247, 243])
}

// Particle_Spawn, Particle_MovementUpdate and sharedFunc_800CFFF8_0_s00.
@Test func raindropsFallAndSplash() {
    let eye = CameraPose(position: [-260, 2, -240], yaw: 0, pitch: 0)
    let center = SIMD2<Float>(-260, -243)
    var field = RainField(), weather = StreetWeather()
    weather.startRain()
    weather.advance(raw: 70_000)
    #expect(weather.drops == 300)

    // Ten drops start with each picture, and each picture shows the last one until the next is complete.
    field.step(weather, camera: eye) { _ in (-0.7, 0) }
    #expect(field.drops(at: 0).isEmpty)
    field.step(weather, camera: eye) { _ in (-0.7, 0) }
    #expect(field.drops(at: 0).count == 10)

    for _ in 0..<60 { field.step(weather, camera: eye) { _ in (-0.7, 0) } }
    var falling = 0, splashes = 0, near = 0
    for drop in field.drops(at: 0.5) {
        switch drop {
        case .falling(let from, let to):
            falling += 1
            #expect(from.y > to.y && to.y >= -0.7 && from.y < 6.04 && from.x == to.x && from.z == to.z)
        case .splash(let point, let step):
            splashes += 1
            #expect(point.y == -0.7 && (2...16).contains(step))
        case .streak, .ripple, .darkFalling: Issue.record("There is no wet surface.")
        }
        let offset = drop.place - center, distance = abs(offset.x) + abs(offset.y)
        #expect(distance <= 6.001)
        if distance < 3 { near += 1 }
    }
    #expect(falling > 60 && splashes > 80)
    // An even spread would put a quarter of the drops there.
    #expect(near > (falling + splashes) * 35 / 100)
}

// Drops stay in the world while the camera moves. At the edge they change sides through the middle.
@Test func raindropsFollowTheCamera() {
    var weather = StreetWeather()
    weather.startRain()
    weather.advance(raw: 70_000)
    var field = RainField(), camera = CameraPose(position: [0, 2, 0], yaw: 0, pitch: 0)
    for _ in 0..<60 { field.step(weather, camera: camera) { _ in (0, 0) } }

    let before = field.drops(at: 0)
    camera.position.x += 0.1
    field.step(weather, camera: camera) { _ in (0, 0) }
    field.step(weather, camera: camera) { _ in (0, 0) }
    let after = Set(field.drops(at: 0).map(\.key))
    #expect(before.filter { after.contains($0.key) }.count > before.count * 7 / 10)

    // A cut scatters them around the new place at once.
    camera.position = [100, 2, 50]
    for _ in 0..<2 { field.step(weather, camera: camera) { _ in (0, 0) } }
    let moved = field.drops(at: 0)
    #expect(!moved.isEmpty)
    #expect(moved.allSatisfy { abs($0.place.x - 100) + abs($0.place.y - 47) <= 6.001 })
}

private extension RainDrop {
    var place: SIMD2<Float> {
        let point =
            switch self {
            case .falling(_, let to), .darkFalling(_, let to), .streak(_, let to, _): to
            case .splash(let center, _), .ripple(let center, _): center
            }
        return [point.x, point.z]
    }

    /// The place in centimetres.
    var key: SIMD2<Int> { SIMD2(Int((place.x * 100).rounded()), Int((place.y * 100).rounded())) }
}
