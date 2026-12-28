import SH1Assets
import SHCore

/// func_800E7380 of MAP7_S03: the boss sinks to the ground, says goodbye and fades away in falling fire, and Harry
/// calls for Cheryl.
///
/// The steps keep the numbers of the original. One that falls through runs the next one on the same tick.
struct IncubatorDeathScene: LastScene {
    /// Q12 pictures a second.
    private enum Rate { static let falls = 27852, burns = 49152, mourns = 26624 }

    /// The parts of the track.
    private enum Pictures { static let falls = 69...143, speaks = 144, burns = 145...201, mourns = 202...301 }

    /// `g_SysWork.lightIntensity`, Q12.
    private enum Light { static let boss = 3276, harry = 2867 }

    /// The step that starts the fire.
    private static let firstFire = 5
    /// Q12. The boss fades away in four seconds.
    private static let gone = 4096, fadeRate = 1024
    /// His state 51. Harry stands and looks at the boss.
    private static let waits = SceneClip(keys: IncubatorFinale.waiting, rate: 2, loops: true, blendRate: 3)
    /// His state 162.
    private static let mourns = SceneClip(
        keys: IncubatorFinale.mourning, rate: 10, blendRate: SceneClip.usualBlend)

    private let track: SceneTrack
    private var speech: SceneSpeech
    private var steps = EventSteps()
    private var timer = SceneTimer()
    private var harry: SceneFigure
    /// How long the boss has been fading, Q12 seconds.
    private var fading = 0

    /// What the last tick asked for.
    private(set) var effects = [LastSceneEffect]()
    private(set) var shot: SceneTrack.Shot
    private(set) var harryPlace: SceneTrack.Place
    private(set) var stage = LastStage()

    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }
    var fires: FallingFires.Order? {
        steps.main < Self.firstFire ? nil : FallingFires.Order(scene: .incubatorDies, step: steps.main)
    }

    /// Whether the ground shakes: Vibration_Rumble on steps 6 to 9.
    var shakes: Bool { (6..<10).contains(steps.main) }

    /// - Parameter pose: Harry as the scene finds him.
    init(_ finale: IncubatorFinale, from pose: PoseSample) {
        track = finale.track
        speech = SceneSpeech(finale.speech, first: IncubatorFinale.firstMessage)
        harry = SceneFigure(holding: pose)
        let start = SceneTimer.pictures(Pictures.falls.lowerBound)
        shot = track.shot(at: start)
        harryPlace = track.place(of: "HERO", at: start) ?? .origin
        stage.boss = track.place(of: "MAR", at: start) ?? .origin
        stage.intensity = Light.boss
    }

    mutating func completeLine() { speech.completeLine() }

    mutating func tick(_ moment: LastSceneMoment, player: inout TownPlayer) {
        let raw = moment.raw
        speech.voice = moment.voices
        effects = []
        switch steps.main {
        case 0...4: sink(raw: raw, hasFallen: moment.hasFallen)
        case 5, 6: burn(raw: raw)
        default: mourn(raw: raw, isBlack: moment.isBlack)
        }
        arrange()
        _ = harry.advance(seconds: moment.seconds)
        player.stage(at: harryPlace.position, facing: harryPlace.yaw, sample: harry.sample, blend: harry.blend)
    }

    // MARK: - Steps

    /// Steps 0 to 4. "Thank you daddy."
    private mutating func sink(raw: Int, hasFallen: Bool) {
        switch steps.main {
        case 0:
            effects += [.fells, .speaks(0), .glows(.falls)]
            harry.play(Self.waits)
            timer.set(to: Pictures.falls.lowerBound)
            steps.increment()
            fallthrough
        case 1:
            _ = timer.advance(raw: raw, rate: Rate.falls, over: Pictures.falls)
            if hasFallen { steps.increment() }
        case 2:
            guard timer.advance(raw: raw, rate: Rate.falls, over: Pictures.falls) else { return }

            effects.append(.stopsVoice)
            steps.increment()
        case 3:
            timer.set(to: Pictures.speaks)
            say(83, raw: raw)
        default: say(85, raw: raw)
        }
    }

    /// Steps 5 and 6.
    private mutating func burn(raw: Int) {
        if steps.main == 5 {
            effects += [.burns(around: nil), .glows(.fades)]
            steps.increment()
        }
        if timer.advance(raw: raw, rate: Rate.burns, over: Pictures.burns) { steps.increment() }
        fading += raw
        stage.bossFade = min((fading * Self.fadeRate) >> 12, Self.gone)
    }

    /// Steps 7 to 13. "You can't leave like this..."
    private mutating func mourn(raw: Int, isBlack: Bool) {
        switch steps.main {
        case 7:
            harry.play(Self.mourns)
            stage.intensity = Light.harry
            effects.append(.removesBoss)
            steps.increment()
            fallthrough
        case 8: say(87, raw: raw)
        case 9: say(88, raw: raw)
        case 10: say(91, raw: raw)
        case 11:
            steps.increment()
            fallthrough
        case 12:
            if steps.command == 0 {
                effects.append(.covers)
                steps.increment(.command)
            } else if isBlack {
                steps.increment()
            }
        default:
            effects.append(.leaves)
            return
        }
        _ = timer.advance(raw: raw, rate: Rate.mourns, over: Pictures.mourns)
    }

    private mutating func say(_ message: Int, raw: Int) {
        let line = speech.say(message, raw: raw)
        if line.stopsVoice { effects.append(.stopsVoice) }
        if let voice = line.voice { effects.append(.speaks(IncubatorFinale.voice(of: voice))) }
        if line.isOver { steps.increment() }
    }

    /// Map_CutsceneObjectsUpdate
    private mutating func arrange() {
        let now = timer.time
        shot = track.shot(at: now)
        harryPlace = track.place(of: "HERO", at: now) ?? harryPlace
        stage.boss = track.place(of: "MAR", at: now) ?? stage.boss
        stage.shine(track, at: now)
    }
}
