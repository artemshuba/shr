import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// `func_800E3244` runs from the disc next to ``CybilRescueScene``, picture by picture.
@Suite(.needsDisc)
struct CybilRescueOracleTests {
    /// Addresses in MAP6_S04.BIN and SLES-01514 that the scene uses.
    private enum Address {
        static let scene: UInt32 = 0x800e_4f50, smoke: UInt32 = 0x800e_9640
        static let time: UInt32 = 0x800e_f97c, angle: UInt32 = 0x800e_f982
        static let idleTurn: UInt32 = 0x800e_f980, hasLostChair: UInt32 = 0x800e_f984
        static let lamp = ConsoleLayout.Address.work + ConsoleLayout.Work.lampPosition
        static let work = ConsoleLayout.Address.work
        static let cybil = work + ConsoleLayout.Work.enemies
        static let parasite = cybil + ConsoleLayout.Character.size
        static let harry = work + ConsoleLayout.Work.harry
        // Calls into the main program.
        static let direct: UInt32 = 0x8008_5a98, fade: UInt32 = 0x8008_5d4c, message: UInt32 = 0x8008_65c4
        static let eye: UInt32 = 0x8008_6674, target: UInt32 = 0x8008_6750, clear: UInt32 = 0x8008_8b74
    }

    /// Harry's clips by the numbers of his states.
    private static let clips: [Int: SceneClip] = [
        170: .drawsBottle, 185: .pours, 160: .retreats, 163: .approaches, 151: .stamps, 161: .kneels,
    ]
    /// Q12 seconds of a picture at 25 a second.
    private static let picture = 164
    /// More pictures than the scene has.
    private static let patience = 4000

    /// Both sides of the comparison.
    private struct Pair {
        var machine: MapMachine
        var scene: CybilRescueScene
        var player: TownPlayer
        var screen = BlackScreen.clear
        /// What the scene of the disc has asked for in this picture.
        var log = [String]()
        private(set) var shots = [String: SIMD3<Int>]()

        init() throws {
            let overlay = try TestDisc.library().file("VIN/MAP6_S04.BIN"), library = try TestDisc.library()
            let map = MapName(6, 4)
            let code = try MapCode(
                overlay: overlay, program: library.program, executable: library.executable, map: map)
            // The smoke has a test of its own.
            machine = MapMachine(
                memory: code.memory,
                code: [code.range.lowerBound..<Address.smoke, Address.smoke + 4..<code.range.upperBound])
            let game = ConsoleLayout.Address.game
            machine.memory.write(game, at: ConsoleLayout.Address.gamePointer)
            machine.memory.write(game + ConsoleLayout.Game.pad, at: ConsoleLayout.Address.padPointer)
            machine.memory.write(UInt16(8), at: game + ConsoleLayout.Game.skip)
            machine.memory.write(ConsoleLayout.Address.savegame, at: ConsoleLayout.Address.savegamePointer)
            machine.memory.write(UInt32(CybilRescueOracleTests.picture), at: ConsoleLayout.Address.realTime)
            machine.memory.write(UInt32(CybilRescueOracleTests.picture), at: ConsoleLayout.Address.worldTime)

            let world = World(
                map: try TestDisc.map(.carousel, loadStory: false), combatAssets: try TestDisc.combatAssets(),
                rules: CombatRules(difficulty: .normal, opponents: .monsterCybil))
            player = world.player
            scene = CybilRescueScene(try #require(world.map.finale).rescue)
        }

        var step: Int { machine.memory.signedWord(Address.work + ConsoleLayout.Work.steps) }

        /// One picture on both sides.
        mutating func advance(angle: Int, skip: Bool) throws {
            log = []
            shots = [:]
            let before = scene.stepNumber
            scene.tick(
                raw: CybilRescueOracleTests.picture, skip: skip, screen: screen, angle: angle, voices: nil,
                player: &player)
            // Both sides wait for the same texts and fades.
            let hasMoved = scene.stepNumber != before

            let clicked = ConsoleLayout.Address.game + ConsoleLayout.Game.pad + ConsoleLayout.Game.clicked
            machine.memory.write(UInt32(skip ? 8 : 0), at: clicked)
            machine.memory.write(UInt16(truncatingIfNeeded: angle), at: Address.angle)
            var log = log, shots = shots
            try machine.run(Address.scene) { call, memory in
                let step = Address.work + ConsoleLayout.Work.steps
                func goOn() {
                    // The timer may have ended the step in this picture already.
                    guard hasMoved, memory.signedWord(step) == before else { return }

                    memory.write(memory.word(step) + 1, at: step)
                }
                switch call.address {
                case Address.smoke: log.append("smoke \(call.number(0))")
                case Address.direct:
                    log.append("\(call.arguments[1] == Address.harry ? "harry" : "cybil") \(call.number(2))")
                case Address.fade where call.number(0) == 2:
                    log.append("fade \(call.number(1)) \(call.number(3))")
                    goOn()
                case Address.message:
                    log.append("message \(call.number(0))")
                    // The first one is a voice without a text and ends nothing.
                    if call.number(0) != CarouselRescue.cry { goOn() }
                case Address.eye: shots["eye"] = [call.number(1), call.number(2), call.number(3)]
                case Address.target: shots["target"] = [call.number(1), call.number(2), call.number(3)]
                case Address.clear: log.append(call.arguments[0] == Address.cybil ? "no cybil" : "no parasite")
                default:
                    switch call.function {
                    case .soundCall: log.append("call \(call.number(0))")
                    case .placedSound: log.append("sound \(call.number(0)) \(call.number(2))")
                    case .adjustPlacedSound:
                        log.append("tune \(call.number(0)) \(call.number(2)) \(call.number(3))")
                    case .stopSound: log.append("stop \(call.number(0))")
                    case .spawn: log.append("spawn")
                    default: break
                    }
                }
                return MapCode.answer(to: call)
            }
            self.log = log
            self.shots = shots

            for case .fade(let fade, let speed) in scene.effects { screen.start(fade, speed: speed) }
            screen.advance(raw: CybilRescueOracleTests.picture)
        }

        /// What the scene of SHR has asked for, in the words of ``log``.
        var effects: Set<String> {
            var words = Set<String>()
            for effect in scene.effects {
                switch effect {
                case .directs(let phase): words.insert("cybil \(phase.rawValue)")
                // A text that ends does it out of sight of the scene.
                case .stopVoice where !log.contains { $0.hasPrefix("message") }: words.insert("call 19")
                case .spawnsParasite: words.insert("spawn")
                case .tunesParasite: words.insert("tune 1624 32 65536")
                case .silencesParasite: words.insert("stop 1624")
                case .clearsParasite: words.insert("no parasite")
                case .empties: words.insert("no cybil")
                case .leave: words.formUnion(["no cybil", "no parasite", "stop 1624", "stop 1625"])
                default: break
                }
            }
            for noise in scene.noises {
                guard case .sound(let cue) = noise.source, noise.volume == CybilRescueScene.parasiteVolume else {
                    continue
                }

                words.insert("sound \(cue.rawValue) \(noise.volume)")
            }
            return words
        }

        func expectSameOrbit(_ picture: Int) {
            guard let eye = shots["eye"], let target = shots["target"] else {
                #expect(!(22...27).contains(step), "\(picture)")
                return
            }

            let memory = machine.memory, lamp = Address.work + ConsoleLayout.Work.lampPosition
            let light = SIMD3(memory.signedWord(lamp), memory.signedWord(lamp + 4), memory.signedWord(lamp + 8))
            let pitch = Float(memory.signedHalf(Address.work + ConsoleLayout.Work.lampPitch))
            let yaw = Float(memory.signedHalf(Address.work + ConsoleLayout.Work.lampYaw))
            let beam = MapLamp.direction(pitch: pitch * .pi / 2048, yaw: yaw * .pi / 2048)
            // The sine of the disc comes from the test and differs in its last digit.
            let slack: Float = 0.002
            #expect(simd_distance(CombatSpace.world(eye), scene.shot.eye) < slack, "\(picture)")
            #expect(simd_distance(CombatSpace.world(target), scene.shot.target) < slack, "\(picture)")
            #expect(simd_distance(CombatSpace.world(light), scene.lamp.position) < slack, "\(picture)")
            #expect(simd_distance(beam, scene.lamp.direction) < slack, "\(picture)")
        }
    }

    /// The step, the timer and everything that the scene asks for are the same in every picture.
    ///
    /// - Parameter press: The picture in which the player wants to skip, or none. Nobody can skip the first one or the
    ///   fades.
    @Test(arguments: [nil, 0, 1, 100, 200, 400, 470, 520, 595, 700, 895, 920, 1080, 1700, 2150])
    func sceneIsTheOneOnTheDisc(_ press: Int?) throws {
        var pair = try Pair(), message = 0, fade = "", steps = Set<Int>(), isOver = false
        for picture in 0..<Self.patience where !isOver {
            try pair.advance(angle: picture * 7 & 4095, skip: picture == press)
            isOver = pair.scene.effects.contains(.leave)
            steps.insert(pair.step)
            let place = "picture \(picture), step \(pair.step)"
            // The game takes the steps back once the scene is over.
            if !isOver { #expect(pair.step == pair.scene.stepNumber, "\(place)") }
            #expect(pair.machine.memory.signedWord(Address.time) == pair.scene.time, "\(place)")

            let words = Dictionary(grouping: pair.log) { $0.split(separator: " ").first.map(String.init) ?? "" }
            let apart = ["harry", "message", "fade", "smoke"],
                asked = pair.log.filter { word in
                    !apart.contains { word.hasPrefix($0) } && word != "stop 1617"
                }
            #expect(Set(asked) == pair.effects, "\(place)")
            for word in words["harry", default: []] {
                let clip = Int(word.dropFirst("harry ".count)).flatMap { Self.clips[$0] }
                #expect(clip?.keys == pair.scene.harryClip.keys, "\(place)")
            }
            #expect(words["smoke", default: []] == pair.scene.smokeCalls(isOver: isOver), "\(place)")

            // Both are called again and again until they are over.
            if let word = words["message"]?.first, let number = Int(word.dropFirst("message ".count)) {
                if number != message { #expect(pair.scene.effects.contains(.speak(number)), "\(place)") }
                message = number
            }
            if let word = words["fade"]?.first {
                if word != fade { #expect(pair.scene.fadeCalls == [word], "\(place)") }
                fade = word
            }
            pair.expectSameOrbit(picture)
            guard !isOver else { break }

            #expect(pair.machine.memory.signedWord(Address.lamp + 0x18) == pair.scene.lamp.intensity, "\(place)")
            #expect((pair.machine.memory.half(Address.hasLostChair) == 1) == pair.scene.isEmpty, "\(place)")
        }

        #expect(isOver && pair.machine.memory.flags.isSuperset(of: [449, 450]))
        // A press in the first picture or in a fade does nothing.
        let isWhole = press == nil || press == 0 || press == 895 || press == 920
        #expect(steps.contains(26) == isWhole, "\(steps.sorted())")
        if pair.scene.isEmpty { #expect(pair.machine.memory.signedHalf(Address.idleTurn) == -122) }
    }
}

extension CybilRescueScene {
    /// The fades that the last tick has begun, as `Event_ScreenFadeCmd` gets them. It gets no speed for the usual one.
    fileprivate var fadeCalls: [String] {
        effects.compactMap { effect in
            guard case .fade(let fade, let speed) = effect else { return nil }

            return "fade \(fade == .covers ? 1 : 0) \(speed == BlackScreen.usualSpeed ? 0 : Int(speed * 4096))"
        }
    }

    /// The calls of `func_800E7944` that the last tick stands for.
    fileprivate func smokeCalls(isOver: Bool) -> [String] {
        var calls = [String]()
        if effects.contains(.directs(.suffers)) { calls.append("smoke 0") }
        if effects.contains(.spawnsParasite) { calls.append("smoke 1") }
        if tracksFumes { calls.append("smoke 2") }
        if isOver || effects.contains(.stopVoice) && harryClip.keys == SceneClip.approaches.keys && stepNumber == 11 {
            calls.append("smoke 3")
        }
        return calls
    }
}
