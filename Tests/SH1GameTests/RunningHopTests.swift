import SHCore
import SH1TestSupport
import Testing
import simd
import SH1Assets
@testable import SH1Game

/// How high Harry is over the ground while no encounter moves him.
///
/// The heights come from an isolated C run of the vertical lines of the EUR source at ae9ba34: the jumps of
/// player_control.c 5225–5230, 5736–5741 and 5825–5830, the gravity of 2523 and Player_PositionUpdate 6901 and
/// 6966–6976. The floor is flat. The jump reads the key that the update before has left, and the first update only
/// selects the run. Native Q12, so up is negative.
struct RunningHopTests {
    /// A run at 120 Hz, with a delta of 34 and a gravity of 335 as in an encounter.
    private struct Reference: CustomTestStringConvertible {
        let action: TownPlayer.Action
        let control: Control
        /// The updates in which he leaves the floor.
        let jumps: [Int]
        /// From the jump until the last update in the air.
        let arc: [Int]

        var testDescription: String { action.rawValue }

        func height(at tick: Int) -> Int {
            guard let jump = jumps.last(where: { $0 <= tick }), tick - jump < arc.count else { return 0 }

            return arc[tick - jump]
        }
    }

    private static let run = Reference(
        action: .run, control: .forward, jumps: [29, 69, 109],
        arc: [
            -40, -77, -112, -144, -173, -199, -223, -244, -262, -277, -289, -299, -306, -310, -311, -310, -306, -299,
            -289, -276, -261, -243, -222, -198, -171, -142, -110, -75, -37,
        ])
    private static let sideArc = [
        -32, -61, -87, -110, -131, -149, -164, -176, -185, -192, -196, -197, -195, -191, -184, -174, -161, -145, -127,
        -106, -82, -55, -26,
    ]
    private static let runs = [
        run, Reference(action: .runRight, control: .stepRight, jumps: [19, 55, 97], arc: sideArc),
        Reference(action: .runLeft, control: .stepLeft, jumps: [25, 67, 103], arc: sideArc),
    ]
    private static let tick: Float = 1 / 120

    private static func height(_ player: TownPlayer) -> Int { GroanerMovement.q(-player.position.y) }

    private static func harry(on street: TownCollision, at point: SIMD2<Float> = [0, 14]) -> TownPlayer {
        var player = TownPlayer(collision: street)
        player.place(at: point, facing: 0, collision: street)
        return player
    }

    @Test(arguments: runs)
    private func hopsWithTheStride(_ run: Reference) throws {
        let street = try combatStreet()
        var player = Self.harry(on: street)
        for tick in 1...run.jumps.last! + run.arc.count {
            player.update(Self.tick, controls: [run.control], running: true, collision: street)
            #expect(player.action == run.action)
            #expect(Self.height(player) == run.height(at: tick), "Update \(tick)")
            #expect(player.grounded == (run.height(at: tick) == 0), "Update \(tick)")
        }
    }

    /// 634 lines, 25 updates a second, as the PAL game runs. It passes key 43 of the first stride without a jump. In
    /// PCSX-Redux SLES-01514 rose by about 230 units.
    @Test func hopsLowerAtThePaceOfThePALGame() throws {
        let street = try combatStreet(), jumps = [7, 24, 32], arc = [-141, -218, -230, -178, -62]
        var player = Self.harry(on: street)
        for tick in 1...48 {
            player.update(164 / 4096, controls: [.forward], running: true, collision: street)
            let sinceJump = tick - (jumps.last { $0 <= tick } ?? .min / 2)
            let height = sinceJump < arc.count ? arc[sinceJump] : 0
            #expect(Self.height(player) == height, "Update \(tick)")
        }
    }

    @Test func otherStepsStayOnTheFloor() throws {
        let street = try combatStreet()
        for controls: Set<Control> in [[.forward], [.backward], [.stepLeft], [.stepRight], [.left], []] {
            var player = Self.harry(on: street, at: .zero)
            for _ in 0..<240 {
                player.update(Self.tick, controls: controls, running: false, collision: street)
                #expect(Self.height(player) == 0 && player.grounded, "\(controls)")
            }
        }
    }

    /// Going up, Player_PositionUpdate puts him on the curb at once. Going down, he falls.
    @Test(arguments: [false, true])
    func curbs(up: Bool) throws {
        let curb = 608
        let fall = [
            -606, -601, -593, -582, -569, -553, -534, -512, -487, -460, -430, -397, -361, -323, -282, -238, -191, -141,
            -89, -34, 0,
        ]
        // The floor changes at Z -0.5, and he walks towards it.
        let street = try combatStreet(curb: Float(up ? curb : -curb) / 4096)
        var player = Self.harry(on: street, at: [0, 0.5])
        var heights = [Int]()
        for _ in 0..<240 {
            player.update(Self.tick, controls: [.forward], running: false, collision: street)
            heights.append(Self.height(player))
        }

        let edge = try #require(heights.firstIndex { $0 != 0 })
        if up {
            #expect(heights[edge...].allSatisfy { $0 == -curb })
        } else {
            #expect(heights[edge...].prefix(fall.count).elementsEqual(fall.map { $0 + curb }))
            #expect(heights.last == curb && zip(heights, heights.dropFirst()).allSatisfy { $0 <= $1 })
        }
        #expect(player.grounded)
    }

    /// Neither the player nor a scene can stop him in the air, but no scene has him jump.
    @Test func landsWhenTheRunEnds() throws {
        let street = try combatStreet(), run = Self.run, jump = run.jumps[0]
        for inScene in [false, true] {
            var player = Self.harry(on: street)
            for _ in 1...jump { player.update(Self.tick, controls: [.forward], running: true, collision: street) }
            for tick in (jump + 1)...(jump + 120) {
                if inScene {
                    player.rest(Self.tick, collision: street)
                } else {
                    player.update(Self.tick, controls: [], running: false, collision: street)
                }
                let expected = tick < run.jumps[1] ? run.height(at: tick) : 0
                #expect(Self.height(player) == expected, "Update \(tick), scene \(inScene)")
            }
        }

        // One update earlier the key of the jump is there, but not the jump.
        for inScene in [false, true] {
            var player = Self.harry(on: street)
            for _ in 1..<jump { player.update(Self.tick, controls: [.forward], running: true, collision: street) }
            #expect(player.sample.frame == 33 && player.grounded)
            if inScene {
                player.rest(Self.tick, collision: street)
            } else {
                player.update(Self.tick, controls: [], running: false, collision: street)
            }
            #expect(Self.height(player) == (inScene ? 0 : run.arc[0]))
        }
    }

    /// A scene that lifts him takes the speed of the jump away, and the floor has him again only after it.
    @Test func ladderEndsTheHop() throws {
        let street = try combatStreet()
        var player = Self.harry(on: street)
        for _ in 1...Self.run.jumps[0] {
            player.update(Self.tick, controls: [.forward], running: true, collision: street)
        }
        player.lift(to: 2, collision: street)
        for _ in 0..<30 {
            player.rest(Self.tick, collision: street)
            #expect(player.position.y == 2)
        }
        player.lift(to: nil, collision: street)
        for _ in 0..<30 {
            player.rest(Self.tick, collision: street)
            #expect(player.position.y == 0 && player.grounded)
        }
    }

    @Test func pictureFollowsTheHop() throws {
        let street = try combatStreet()
        var player = Self.harry(on: street)
        for _ in 0..<80 {
            let old = player
            player.update(Self.tick, controls: [.forward], running: true, collision: street)
            let shown = player.interpolated(from: old, fraction: 0.5, step: Double(Self.tick))
            #expect(abs(shown.position.y - (old.position.y + player.position.y) / 2) < 1e-6)
        }
    }

    // MARK: - Places of the story without a fight

    /// The stairs behind the gate go down by 0.75 m at 45°. Player_PositionUpdate slows him there by the slope, so even
    /// a hop from the top step stays under the 0.65 m that would make him fall.
    @Test(.needsDisc, arguments: [120, 25])
    func stairsOfTheAlley(hz: Int) throws {
        let street = TownCollision(map: try TestDisc.map(.opening, loadStory: false))
        let top: Float = -236, bottom: Float = -230.5, lowerFloor = 3088
        let phases = 40, stride: Float = 0.1
        for phase in 0..<phases {
            var player = Self.harry(on: street, at: [-91, top - 8 + Float(phase) * stride])
            player.place(at: player.groundPosition, facing: .pi, collision: street)
            for goesDown in [true, false] {
                func isThere() -> Bool { goesDown ? player.position.z > bottom : player.position.z < top }
                for _ in 0..<(hz * 5) where !isThere() {
                    player.update(1 / Float(hz), controls: [.forward], running: true, collision: street)
                    let ground = try #require(street.ground(player.groundPosition))
                    let gap = GroanerMovement.q(-ground) - Self.height(player)
                    #expect((0..<PlayerFall.drop).contains(gap), "\(player.position)")
                }
                #expect(isThere())
                for _ in 0..<hz { player.rest(1 / Float(hz), collision: street) }
                #expect(player.grounded && Self.height(player) == (goesDown ? lowerFloor : 0))
                player.place(at: player.groundPosition, facing: goesDown ? 0 : .pi, collision: street)
            }
        }
    }

    /// Without combat assets no location has an encounter. In the story only the streets and the alley before the
    /// nightmare are like that: in the café Harry has the pistol as soon as he can walk.
    @Test(.needsDisc, arguments: [Location.opening, .cafe])
    func hopsInTheWorld(of location: Location) throws {
        var world = World(map: try TestDisc.map(location))
        world.finishForExploration()
        world.advance(seconds: 1 / 60, controls: [], running: false)
        #expect(world.combat == nil && !world.inCutscene)

        var heights = [Int]()
        for _ in 0..<Self.run.jumps[1] {
            world.advance(seconds: 1 / 120, controls: [.forward], running: true)
            let ground = try #require(world.collision.ground(world.player.groundPosition))
            heights.append(Self.height(world.player) + GroanerMovement.q(ground))
        }
        #expect(heights.min() == Self.run.arc.min() && heights.max() == 0, "\(heights)")
    }
}
