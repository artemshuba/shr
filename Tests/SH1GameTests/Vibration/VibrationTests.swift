import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The scripts of bodyprog/vibration.c on the frames of PAL: 164 units of raw time make twelve ticks.
struct VibrationTests {
    /// 25 frames a second, as most of the game runs.
    private static let frame = 164

    /// What the motors do on each frame.
    private func levels(_ request: Vibration.Request, frames: Int) -> [MotorLevels] {
        var vibration = Vibration()
        vibration.play(request)
        return (0..<frames).map { _ in
            vibration.advance(raw: Self.frame)
            return vibration.motors
        }
    }

    @Test func wavesFollowTheirSamples() {
        // Nine ticks a sample, 45 in all.
        #expect(levels(.init(script: .gunshot), frames: 5).map(\.large) == [168, 224, 224, 168, 0])
        // The levels grow with the strength and stop at the top.
        #expect(levels(.init(script: .gunshot, strength: 64), frames: 1).map(\.large) == [84])
        #expect(levels(.init(script: .blows, strength: 224), frames: 1).map(\.large) == [255])
        // A slash goes from one sample to the next: nine of 15 ticks from 160 to 140, then six from 140 to 70.
        #expect(levels(.init(script: .slash), frames: 4).map(\.large) == [160, 160, 147, 111])
    }

    @Test func onlyShotsAddUp() {
        var vibration = Vibration()
        vibration.play(.init(script: .damage))
        vibration.advance(raw: Self.frame * 3)
        vibration.play(.init(script: .damage, strength: 255))
        vibration.advance(raw: Self.frame)
        #expect(vibration.motors.large == 96)

        // The strongest one counts.
        vibration.play(.init(script: .gunshot, strength: 160))
        vibration.advance(raw: Self.frame)
        #expect(vibration.motors.large == 168 * 160 / 128)
        vibration.play(.init(script: .clearAll))
        vibration.advance(raw: Self.frame)
        #expect(vibration.motors == .off)
    }

    @Test func heartGetsFaster() {
        let points = [0, 1, 20, 21, 31, 41, 51, 60, 61, 100]
        #expect(
            points.map { VibrationScript.heartbeat(health: $0 * 4096) } == [
                .heartbeatStops, .heartbeatUnder20, .heartbeatUnder20, .heartbeatUnder30, .heartbeatUnder40,
                .heartbeatUnder50, .heartbeatUnder60, .heartbeatUnder60, nil, nil,
            ])

        // Beats at ticks 30 to 45 and 105 to 135, and the next round after 270.
        let beats = levels(.init(script: .heartbeatUnder20), frames: 23)
        #expect(beats.indices.filter { beats[$0].isSmallOn } == [3, 9, 10, 11])
        #expect(beats.allSatisfy { $0.large == 0 })
    }

    @Test func deadHeartStaysSilent() {
        var vibration = Vibration()
        vibration.play(.init(script: .heartbeatStops))
        for _ in 0..<300 { vibration.advance(raw: Self.frame) }
        vibration.play(.init(script: .heartbeatUnder20))
        var beats = false
        for _ in 0..<30 {
            vibration.advance(raw: Self.frame)
            beats = beats || vibration.motors.isSmallOn
        }
        #expect(!beats)
    }

    /// Vibration_DamageRumble
    @Test func damageSetsTheStrength() {
        let damages = [1, 5 * 4096 - 1, 5 * 4096, 10 * 4096, 12 * 4096, 25 * 4096, 25 * 4096 + 1]
        #expect(damages.map { Vibration.Request.damage($0).strength } == [100, 100, 100, 125, 125, 200, 200])
    }

    @Test func engineShakesAtRandom() {
        var shake = EngineShake(), random = CombatRandom()
        // Two pictures a frame. The saw waits for five of them, once.
        var strengths = [Int]()
        for _ in 0..<5 {
            shake.advance(Self.frame, weapon: .chainsaw, random: &random)
            strengths.append(shake.request.strength)
        }
        #expect(strengths[0] == 32 && strengths[1] == 32)
        #expect(zip(strengths.dropFirst(), strengths.dropFirst(2)).allSatisfy { (20..<36).contains($1 - $0) })
    }

    @Test func fightShakesTheController() {
        var range = RangeFixture(distance: 2)
        range.tap(.attack)
        var scripts = [VibrationScript]()
        for _ in 0..<240 {
            range.advance(1)
            scripts += range.scene.takeShakes().map(\.script)
        }
        #expect(scripts == [.gunshot])

        range.scene.injury.contact(30 * 4096, from: 0)
        var shakes = [Vibration.Request]()
        for _ in 0..<12 {
            range.advance(1)
            shakes += range.scene.takeShakes()
        }
        #expect(shakes.contains(.init(script: .damage, strength: 200)))
    }

    @Test(.needsDisc) func worldFollowsTheOption() throws {
        var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        world.finishForExploration()
        world.vibration.play(.init(script: .rumble))
        world.advance(seconds: 0.1, controls: [], running: false)
        world.advance(seconds: 0.1, controls: [], running: false)
        let level = world.motors.large
        world.options.vibrates = false
        let silent = world.motors
        #expect(level > 0 && silent == .off)
    }
}
