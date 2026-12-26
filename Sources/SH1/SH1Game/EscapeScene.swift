import SH1Assets
import SHCore

/// func_800E86BC of MAP7_S03: Harry runs away with the baby through falling fire, the woman who gave it to him stays
/// behind, and he comes out into the snow.
struct EscapeScene: LastScene {
    /// The parts of the tracks. The timer comes from the scene before, far beyond the first part, so only its last
    /// picture shows.
    private enum Pictures {
        static let sets = 0...89, runs = 90...160, lies = 0...60, comesOut = 161...291
    }

    /// The way that Harry runs on goes by under him, func_800E98EC. Metres and metres a second
    private enum Way {
        static let middle = SIMD3<Float>(100, 0, 140), length: Float = 20, speed: Float = 2.67
        /// A piece under him, and one on each side of it.
        static let pieces: [Float] = [0, 1, -1]
    }

    /// Q12 pictures a second.
    private static let rate = 40960
    /// A draw without these bits makes embers burst.
    private static let burstMask = 0x70
    /// The step after which Harry is outside, those that hold the embers, and the first one without fire.
    private static let outside = 8, still = 1...3, firstFire = 1
    /// The steps in which the controller shakes.
    private static let shaking = 1..<6
    /// The light goes over from the fire to the haze in percent, Q12: where it starts, and how much a second.
    private static let hazeStart = 70 * 4096, hazeRate = 10, hazeEnd = 100
    /// Shares of the picture a second.
    private static let whiteSpeed = 1.0

    private enum View { case before, fire, woman, haze }

    private let finale: IncubusFinale
    private var steps = EventSteps()
    private var timer = SceneTimer()
    private var harry: SceneFigure
    private var woman = SceneFigure(.womanLies)
    private var view = View.before
    private var way: Float = 0
    /// Since the light began to change, Q12 seconds.
    private var clearing = 0

    private(set) var effects = [LastSceneEffect]()
    private(set) var shot: SceneTrack.Shot
    private(set) var harryPlace: SceneTrack.Place
    private(set) var stage = LastStage()
    private(set) var fires: FallingFires.Order?

    var shakes: Bool { Self.shaking.contains(steps.main) }

    /// - Parameter pose: Harry as the scene finds him.
    init(_ finale: IncubusFinale, from pose: PoseSample) {
        self.finale = finale
        harry = SceneFigure(holding: pose)
        timer.set(to: IncubusDeathScene.end)
        shot = finale.deathTrack.shot(at: timer.time)
        harryPlace = finale.deathTrack.place(of: "HERO", at: timer.time) ?? .origin
    }

    mutating func tick(_ moment: LastSceneMoment, player: inout TownPlayer) {
        effects = []
        // What the step finds as it begins.
        let hasFire = view == .fire || view == .woman, hasBegun = steps.main >= Self.outside
        switch steps.main {
        case 0...3: run(moment)
        case 4...7: stay(moment)
        default: comeOut(moment)
        }

        if harry.advance(seconds: moment.seconds).hasStepped, view != .woman { effects.append(.steps) }
        if view == .fire || view == .haze {
            way = (way + Way.speed * Float(moment.seconds)).truncatingRemainder(dividingBy: Way.length)
        }
        order(hasFire: hasFire || view == .fire)
        stage.snows = hasBegun
        arrange()
        player.stage(at: harryPlace.position, facing: harryPlace.yaw, sample: harry.sample, blend: harry.blend)
    }

    // MARK: - Steps

    /// Steps 0 to 3
    private mutating func run(_ moment: LastSceneMoment) {
        switch steps.main {
        case 0:
            if steps.command == 0 {
                effects.append(.changesSong(FinaleMusic.incubatorSong))
                steps.increment(.command)
            } else if !moment.isChangingSong {
                steps.increment()
            }
        case 1:
            harry.play(.harryRuns)
            view = .fire
            effects += [.reveals, .burns(around: harryPlace.position)]
            steps.increment()
            fallthrough
        case 2: play(Pictures.sets, raw: moment.raw)
        default: play(Pictures.runs, raw: moment.raw)
        }
    }

    /// Steps 4 to 7
    private mutating func stay(_ moment: LastSceneMoment) {
        switch steps.main {
        case 4:
            harry.play(.harryWaits)
            view = .woman
            timer.set(to: 0)
            effects.append(.sets(LastFight.Flag.songEnds))
            steps.increment()
            fallthrough
        case 5: play(Pictures.lies, raw: moment.raw)
        case 6:
            if steps.command == 0 {
                effects.append(.covers)
                steps.increment(.command)
            } else if moment.isBlack {
                steps.increment()
            }
        default:
            effects.append(.speaks(IncubusFinale.song))
            steps.increment()
        }
    }

    /// Steps 8 to 12
    private mutating func comeOut(_ moment: LastSceneMoment) {
        switch steps.main {
        case 8:
            harry.play(.harryRuns)
            view = .haze
            timer.set(to: Pictures.comesOut.lowerBound)
            effects.append(.reveals)
            steps.increment()
            fallthrough
        case 9:
            play(Pictures.comesOut, raw: moment.raw)
            clearing += moment.raw
            stage.haze = min((Self.hazeStart + clearing * Self.hazeRate) / Self.hazeEnd, 4096)
        case 10:
            stage.opensBars = true
            effects.append(.whitens(Self.whiteSpeed))
            steps.increment()
        case 11: if moment.isWhite { steps.increment() }
        default: effects += [.hushes(.tremor), .hushes(.lastTremor), .stopsVoice, .leaves]
        }
    }

    private mutating func play(_ pictures: ClosedRange<Int>, raw: Int) {
        if timer.advance(raw: raw, rate: Self.rate, over: pictures) { steps.increment() }
    }

    // MARK: - What there is to see

    /// The end of func_800E86BC
    private mutating func order(hasFire: Bool) {
        guard hasFire, view != .haze else {
            fires = nil
            return
        }

        fires = FallingFires.Order(
            scene: .escape, step: steps.main, burstMask: Self.burstMask, holdsEmbers: view == .fire)
    }

    /// Map_CutsceneObjectsUpdate and func_800E98EC
    private mutating func arrange() {
        let now = timer.time
        let track =
            switch view {
            case .before: finale.deathTrack
            case .fire, .haze: finale.escapeTrack
            case .woman: finale.womanTrack
            }
        shot = track.shot(at: now)
        stage.shine(track, at: now)
        stage.figures = []
        stage.hidesHarry = view == .woman
        stage.holdsBaby = view == .fire || view == .haze
        if view == .woman {
            let place = track.place(of: "BAR", at: now) ?? .origin
            stage.figures = [woman.shown(finale.woman, at: place, look: .blends)]
        } else {
            harryPlace = track.place(of: "HERO", at: now) ?? harryPlace
        }

        let kinds: [MapProp.Kind] =
            switch view {
            case .fire: [.otherWay, .otherDepths]
            case .haze: [.realWay]
            case .before, .woman: []
            }
        stage.parts = Way.pieces.flatMap { piece in
            let place = Way.middle + [0, 0, way + piece * Way.length]
            return kinds.map { MovingPart($0, at: SceneTrack.Place(position: place, yaw: 0, pitch: 0)) }
        }
    }
}
