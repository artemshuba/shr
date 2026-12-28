import SH1Assets
import SHCore

/// func_800E62CC of MAP7_S03: the Incubus burns up in its own lightning. The woman whom it leaves behind gives Harry the
/// baby and shows him the way out, and Kaufmann drags himself after them.
struct IncubusDeathScene: LastScene {
    /// The parts of the track.
    private enum Pictures {
        static let faces = 0...24, dies = 25...175, recoils = 176...200, burns = 176...253
        static let appears = 254...314, kneels = 315...420, bears = 421...475, holdsOut = 476...536
        static let gives = 537...600, takes = 601...619, falls = 601...635, lies = 636...653, holds = 654...721
        static let points = 722...752, waits = 753...843, leaves = 844...935, follows = 1059...1122
    }

    /// Q12 pictures a second.
    private static let rate = 40960
    /// 0.3 s before the voice.
    private static let pause = 1228
    /// Q12. How fast the light of the Incubus and of the woman changes, 0.15 and 0.25 a second, and where hers starts.
    private static let gone = 4096, burnRate = 614, appearRate = 1024, faint = 3076
    /// The picture from which embers burst.
    private static let firstEmbers = SceneTimer.pictures(700)
    /// The step that starts the fire, those with the first and with the second star, and the one that quiets the embers.
    private static let firstFire = 11, firstStar = 30...32, secondStar = 33...39, quietStep = 34
    /// Q8
    private static let quietVolume = 32
    /// The step from which the controller shakes.
    private static let firstShake = 12

    /// `D_800F4824`
    private enum Sparks { case none, bursts, fades }

    /// Where the track stops for good.
    static let end = Pictures.follows.upperBound

    private let finale: IncubusFinale
    private var steps = EventSteps()
    private var timer = SceneTimer()
    private var harry: SceneFigure
    private var woman = SceneFigure(SceneClip(keys: 0...0, rate: 0))
    private var kaufmann = SceneFigure(SceneClip(keys: 0...0, rate: 0))
    /// Nil while she is not there.
    private var womanLook: BodyLook?
    /// How much of her light is missing, from 0 to 1.
    private var womanFade: Float = 0
    private var showsKaufmann = false, showsBaby = false
    /// How long the light of a body has been changing, Q12 seconds.
    private var fading = 0
    /// Where the Incubus has stood last.
    private var ashes = SIMD3<Float>.zero
    private var sparks = Sparks.none

    private(set) var effects = [LastSceneEffect]()
    private(set) var shot: SceneTrack.Shot
    private(set) var harryPlace: SceneTrack.Place
    private(set) var stage = LastStage()
    private(set) var fires: FallingFires.Order?

    var shakes: Bool { steps.main >= Self.firstShake }

    /// - Parameter pose: Harry as the scene finds him.
    init(_ finale: IncubusFinale, from pose: PoseSample) {
        self.finale = finale
        harry = SceneFigure(holding: pose)
        shot = finale.deathTrack.shot(at: 0)
        harryPlace = finale.deathTrack.place(of: "HERO", at: 0) ?? .origin
        stage.boss = finale.deathTrack.place(of: "BOS", at: 0) ?? .origin
    }

    mutating func tick(_ moment: LastSceneMoment, player: inout TownPlayer) {
        effects = []
        switch steps.main {
        case 0...4: die(raw: moment.raw)
        case 5...8: burn(raw: moment.raw)
        case 9...16: appear(raw: moment.raw)
        case 17...26: give(raw: moment.raw)
        case 27...37: leave(raw: moment.raw)
        default: follow(moment)
        }
        order()

        if harry.advance(seconds: moment.seconds).hasStepped { effects.append(.steps) }
        _ = woman.advance(seconds: moment.seconds)
        _ = kaufmann.advance(seconds: moment.seconds)
        arrange()
        player.stage(at: harryPlace.position, facing: harryPlace.yaw, sample: harry.sample, blend: harry.blend)
    }

    // MARK: - Steps

    /// Steps 0 to 4
    private mutating func die(raw: Int) {
        switch steps.main {
        case 0:
            harry.play(.harryFaces)
            timer.set(to: 0)
            steps.increment()
            fallthrough
        case 1: run(Pictures.faces, raw: raw)
        case 2:
            effects.append(.preparesVoice(IncubusFinale.death))
            steps.wait(Self.pause, raw: raw)
        case 3:
            effects += [.speaks(IncubusFinale.death), .kills]
            steps.increment()
            fallthrough
        default: run(Pictures.dies, raw: raw)
        }
    }

    /// Steps 5 to 8
    private mutating func burn(raw: Int) {
        switch steps.main {
        case 5:
            harry.play(.harryRecoils)
            stage.bossGlows = true
            effects.append(.glows(.strikes))
            steps.increment()
            fallthrough
        case 6: run(Pictures.recoils, raw: raw, clamps: false)
        case 7:
            effects.append(.glows(.swells))
            steps.increment()
            fallthrough
        default:
            run(Pictures.burns, raw: raw)
            fading += raw
            stage.bossFade = min((fading * Self.burnRate) >> 12, Self.gone)
        }
    }

    /// Steps 9 to 16
    private mutating func appear(raw: Int) {
        switch steps.main {
        case 9:
            woman.play(.womanAppears)
            fading = 0
            ashes = stage.boss.position
            effects += [.removesBoss, .glows(.flickers), .sets(LastFight.Flag.womanAppears)]
            steps.increment()
            fallthrough
        case 10:
            run(Pictures.appears, raw: raw)
            fading += raw
            womanLook = .glows
            womanFade = Float(max(0, Self.faint - (fading * Self.appearRate) >> 12)) / 4096
        case 11:
            harry.play(.harryLooks)
            woman.play(.womanKneels)
            womanLook = .solid
            womanFade = 0
            effects += [.burns(around: ashes), .sets(LastFight.Flag.womanKneels)]
            steps.increment()
            fallthrough
        case 12: run(Pictures.kneels, raw: raw)
        case 13:
            woman.play(.womanBears)
            effects.append(.glows(.settles))
            steps.increment()
            fallthrough
        case 14: run(Pictures.bears, raw: raw)
        case 15: skip(Pictures.holdsOut, raw: raw)
        default: run(Pictures.holdsOut, raw: raw)
        }
    }

    /// Steps 17 to 26
    private mutating func give(raw: Int) {
        switch steps.main {
        case 17:
            woman.play(.womanGives)
            showsBaby = true
            effects += [.hums(.tremor), .glows(.parts)]
            steps.increment()
            fallthrough
        case 18: run(Pictures.gives, raw: raw)
        case 19:
            harry.play(.harryTakes)
            womanLook = .blends
            showsBaby = false
            steps.increment()
            fallthrough
        case 20: run(Pictures.takes, raw: raw, clamps: false)
        case 21:
            woman.play(.womanFalls)
            steps.increment()
            fallthrough
        case 22: run(Pictures.falls, raw: raw)
        case 23: skip(Pictures.lies, raw: raw)
        case 24: run(Pictures.lies, raw: raw)
        case 25:
            harry.play(.harryHolds)
            steps.increment()
            fallthrough
        default: run(Pictures.holds, raw: raw)
        }
    }

    /// Steps 27 to 33. The next ones belong to Cybil, who is not there.
    private mutating func leave(raw: Int) {
        switch steps.main {
        case 27:
            woman.play(.womanPoints)
            effects += [.hushes(.tremor), .hums(.lastTremor)]
            steps.increment()
            fallthrough
        case 28: run(Pictures.points, raw: raw)
        case 29:
            harry.play(.harryHolds)
            woman.play(.womanWaits)
            effects.append(.sets(LastFight.Flag.womanKneels))
            steps.increment()
            fallthrough
        case 30: run(Pictures.waits, raw: raw)
        case 31:
            harry.play(.harryLeaves)
            steps.increment()
            fallthrough
        case 32: run(Pictures.leaves, raw: raw)
        default: steps.set(.main, to: 38)
        }
    }

    /// Steps 38 to 42
    private mutating func follow(_ moment: LastSceneMoment) {
        switch steps.main {
        case 38: steps.increment()
        case 39:
            kaufmann.play(.kaufmannComes)
            showsKaufmann = true
            steps.increment()
            fallthrough
        case 40: run(Pictures.follows, raw: moment.raw)
        case 41:
            if steps.command == 0 {
                effects.append(.covers)
                steps.increment(.command)
            } else if moment.isBlack {
                steps.increment()
            }
        default:
            showsKaufmann = false
            effects += [.hushes(.lastTremor), .leaves]
        }
    }

    private mutating func run(_ pictures: ClosedRange<Int>, raw: Int, clamps: Bool = true) {
        if timer.advance(raw: raw, rate: Self.rate, over: pictures, clamps: clamps) { steps.increment() }
    }

    /// A step that lasts for one frame whatever the track shows.
    private mutating func skip(_ pictures: ClosedRange<Int>, raw: Int) {
        _ = timer.advance(raw: raw, rate: Self.rate, over: pictures)
        steps.increment()
    }

    // MARK: - What there is to see

    /// The end of func_800E62CC
    private mutating func order() {
        guard steps.main >= Self.firstFire else { return }

        var order = FallingFires.Order(scene: .incubusDies, step: steps.main)
        switch sparks {
        case .none: if timer.time > Self.firstEmbers { sparks = .bursts }
        case .bursts:
            order.burstMask = 0x70
            if steps.main >= Self.quietStep {
                order.emberVolume = Self.quietVolume
                sparks = .fades
            }
        case .fades:
            order.burstMask = 0xf8
            order.emberVolume = Self.quietVolume
        }
        if Self.firstStar.contains(steps.main) {
            order.stars = [0]
        } else if Self.secondStar.contains(steps.main) {
            order.stars = [1, 1]
        }
        fires = order
    }

    /// Map_CutsceneObjectsUpdate
    private mutating func arrange() {
        let track = finale.deathTrack, now = timer.time
        func place(_ name: String) -> SceneTrack.Place { track.place(of: name, at: now) ?? .origin }

        shot = track.shot(at: now)
        harryPlace = place("HERO")
        stage.boss = place("BOS")
        stage.shine(track, at: now)
        stage.parts = showsBaby ? [MovingPart(.baby, at: place("BABY"))] : []
        stage.holdsBaby = holdsBaby
        stage.figures = []
        if let womanLook {
            stage.figures.append(woman.shown(finale.woman, at: place("BAR"), look: womanLook, fade: womanFade))
        }
        if showsKaufmann { stage.figures.append(kaufmann.shown(finale.kaufmann, at: place("KAU"))) }
    }

    /// func_8003D01C as Harry has taken the baby.
    private var holdsBaby: Bool {
        switch harry.clip.keys {
        case IncubusFinale.HarryKeys.takes: harry.key >= IncubusFinale.HarryKeys.hasBaby
        case IncubusFinale.HarryKeys.holds, IncubusFinale.HarryKeys.leaves: true
        default: false
        }
    }
}
