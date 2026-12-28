import SH1Assets
import SHCore
import simd

/// MAP0_S01, MapEvent_CafeCutscene. Harry wakes up in the café and talks to Cybil, who leaves him her pistol.
///
/// The steps keep the numbers of the original. One that falls through runs the next one on the same tick.
struct CafeTalkScene: Sendable {
    /// What the scene asks of the world.
    enum Effect: Equatable, Sendable {
        case fade(BlackScreen.Fade)
        case speak(Int)
        /// Sd_XaPreLoadAudioPreTaskAdd
        case prepareVoice(Int)
        /// SD_Call(19).
        case stopVoice
        case giveHandgun
        /// Control is back. SD_Call(23) also ends the song.
        case leave
    }

    /// The steps that can be skipped, and where a skip leads.
    private static let skippable = 6...46, skipStep = 52
    private static let lastStep = 51
    /// How far Cybil has come with sitting down.
    private enum Seating { case stands, sitsDown, sits }

    /// Q12 seconds.
    private enum Pause {
        static let name = 4915, warning = 6144, thought = 2457, darkness = 2048
    }

    /// Q12(7.8) pictures a second.
    private static let wakingRate = 31949

    /// The door, where Cybil leaves.
    private static let door = SIMD3<Float>(0.8, 1.2, -269.5)
    private static let doorVolume = 128
    /// Harry's own sounds and steps, Q8(0.25).
    private static let harryVolume = 64
    /// The picture that Harry holds as control returns.
    static let lastPicture = 308

    private let track: SceneTrack
    private var speech: SceneSpeech
    private var steps = EventSteps()
    private var timer = SceneTimer()
    private var seating = Seating.stands
    private var harry = SceneFigure(.sleeps)
    /// Nil once she has left.
    private(set) var cybil: Cybil? = Cybil()

    /// What the last tick asked for.
    private(set) var effects = [Effect]()
    private(set) var noises = [SceneNoise]()
    /// The camera and everybody's place for this picture. The last one stays when the timer stops.
    private(set) var shot: SceneTrack.Shot
    private(set) var place: SceneTrack.Place

    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }
    /// Harry shows the pistol only while he puts it away.
    var showsPistol: Bool { isTakingPistol && SceneClip.pistolKeys.contains(harry.key) }
    private var isTakingPistol: Bool { harry.clip.keys == SceneClip.takesPistol.keys }

    init(_ cafe: CafeTrack) {
        track = cafe.talk
        speech = SceneSpeech(cafe.messages, first: CafeTrack.firstMessage)
        shot = cafe.talk.shot(at: 0)
        place = cafe.talk.place(of: "HERO", at: 0) ?? .origin
    }

    mutating func completeLine() { speech.completeLine() }

    /// - Parameters:
    ///   - raw: Q12 seconds.
    ///   - skip: Whether the player has asked to skip the scene.
    ///   - screen: The black that the scene fades in and out.
    ///   - voices: What the voices do.
    mutating func tick(
        raw: Int, skip: Bool, screen: BlackScreen, voices: VoiceStream.State, player: inout TownPlayer
    ) {
        speech.voice = voices
        effects = []
        noises = []
        if skip && Self.skippable.contains(steps.main) {
            speech.stop()
            steps.set(.main, to: Self.skipStep)
        }

        advanceSteps(raw: raw, screen: screen)
        if timer.time >= 0 { arrange() }
        animate(seconds: Double(raw) / 4096)
        player.stage(at: place.position, facing: place.yaw, sample: harry.sample, blend: harry.blend)
    }

    // MARK: - Steps

    private mutating func advanceSteps(raw: Int, screen: BlackScreen) {
        switch steps.main {
        case 0..<9: wake(raw: raw, screen: screen)
        case 9..<18: meet(raw: raw)
        case 18..<32: getUp(raw: raw)
        case 32..<45: takePistol(raw: raw)
        default: part(raw: raw, screen: screen)
        }
    }

    /// Steps 0 to 8. "Was I dreaming?"
    private mutating func wake(raw: Int, screen: BlackScreen) {
        switch steps.main {
        case 0:
            timer.set(to: 0)
            steps.increment()
            fallthrough
        case 1:
            // Track 9 is on since the map has loaded, so there is nothing to change.
            steps.increment()
        case 2:
            harry.play(.sleeps)
            effects.append(.fade(.reveals))
            steps.increment()
        case 3:
            steps.increment()
            fallthrough
        case 4:
            if screen.isClear { steps.increment() }
        case 5:
            steps.increment()
            fallthrough
        case 6: play(raw, rate: Self.wakingRate, 0...5, clamps: false, continues: true)
        case 7:
            play(raw, rate: Self.wakingRate, 0...26)
            say(16, raw: raw)
        default: play(raw, rate: Self.wakingRate, 0...26, continues: true)
        }
    }

    /// Steps 9 to 17. Cybil asks how he feels, and sits down.
    private mutating func meet(raw: Int) {
        if steps.main == 9 {
            harry.play(.wakes)
            cybil?.isVisible = true
            steps.increment()
        }
        switch steps.main {
        case 10...13:
            switch steps.main {
            case 10: say(17, raw: raw)
            case 11: say(18, raw: raw)
            case 12:
                if timer.time == SceneTimer.pictures(48) && seating == .sits { steps.set(.main, to: 13) }
            default: say(19, raw: raw)
            }
            play(raw, rate: 4 * 4096, 27...48)
            seatCybil()
        case 14:
            play(raw, rate: 3 * 4096, 49...139)
            say(26, raw: raw)
        case 15:
            timer.set(to: 140)
            steps.increment()
            fallthrough
        case 16: say(36, raw: raw)
        default: steps.wait(Pause.name, raw: raw)
        }
    }

    private mutating func seatCybil() {
        if seating == .stands && timer.time > SceneTimer.pictures(38) {
            cybil?.change(to: .sitsDown)
            harry.play(.sits)
            seating = .sitsDown
        }
        if seating == .sitsDown && cybil?.figure.isOver == true {
            cybil?.change(to: .sits)
            seating = .sits
        }
    }

    /// Steps 18 to 31. Harry wants to leave, and she stops him.
    private mutating func getUp(raw: Int) {
        switch steps.main {
        case 18:
            harry.play(.rises)
            steps.increment()
            fallthrough
        case 19: play(raw, rate: 10 * 4096, 141...152, clamps: false, continues: true)
        case 20:
            harry.play(.walks)
            steps.increment()
            fallthrough
        case 21:
            play(raw, rate: 10 * 4096, 141...159, continues: true)
            effects.append(.prepareVoice(CafeTrack.shoutMessage))
        case 22:
            cybil?.change(to: .shouts)
            effects.append(.speak(CafeTrack.shoutMessage))
            steps.increment()
            fallthrough
        case 23:
            play(raw, rate: 10 * 4096, 160...173)
            // Its voice comes on its own.
            say(CafeTrack.shoutMessage, raw: raw, isVoiced: false)
        case 24:
            harry.play(.turnsBack)
            steps.increment()
            fallthrough
        case 25:
            play(raw, rate: 10 * 4096, 174...184)
            say(45, raw: raw)
        case 26:
            harry.play(.stands)
            cybil?.change(to: .blocks)
            steps.increment()
            fallthrough
        case 27:
            play(raw, rate: 10 * 4096, 185...194)
            say(46, raw: raw)
        case 28:
            timer.set(to: 195)
            cybil?.change(to: .stands)
            steps.increment()
            fallthrough
        case 29: say(47, raw: raw)
        case 30: steps.wait(Pause.warning, raw: raw)
        default: say(50, raw: raw)
        }
    }

    /// Steps 32 to 44. She comes up to him with her pistol.
    private mutating func takePistol(raw: Int) {
        switch steps.main {
        case 32:
            cybil?.change(to: .walks)
            steps.increment()
            fallthrough
        case 33: play(raw, rate: 20 * 4096, 207...222, continues: true)
        case 34:
            cybil?.change(to: .offersPistol)
            steps.increment()
            fallthrough
        case 35:
            play(raw, rate: 5 * 4096, 223...251)
            say(52, raw: raw)
        case 36:
            play(raw, rate: 5 * 4096, 223...251)
            steps.wait(Pause.thought, raw: raw)
        case 37:
            play(raw, rate: 5 * 4096, 223...251)
            say(56, raw: raw)
        case 38:
            cybil?.change(to: .givesPistol)
            harry.play(.takesPistol)
            steps.increment()
            fallthrough
        case 39:
            play(raw, rate: 10 * 4096, 252...280)
            say(58, raw: raw)
        case 40: play(raw, rate: 10 * 4096, 252...280, continues: true)
        case 41:
            cybil?.change(to: .stands)
            steps.increment()
            fallthrough
        case 42: play(raw, rate: 10 * 4096, 281...296, continues: true)
        case 43:
            harry.play(.stands)
            timer.set(to: 297)
            steps.increment()
            fallthrough
        default: say(59, raw: raw)
        }
    }

    /// Steps 45 to 53. Cybil leaves.
    private mutating func part(raw: Int, screen: BlackScreen) {
        switch steps.main {
        case 45:
            harry.play(.watches)
            cybil?.change(to: .walks)
            steps.increment()
            fallthrough
        case 46: play(raw, rate: 10 * 4096, 298...Self.lastPicture, continues: true)
        case 47:
            cybil?.isVisible = false
            noises.append(SceneNoise(source: .sound(.cafeDoor), position: Self.door, volume: Self.doorVolume))
            steps.increment()
            fallthrough
        case 48:
            cybil = nil
            effects += [.stopVoice, .giveHandgun]
            steps.increment()
        case 49: cover(screen)
        case 50:
            timer.set(to: Self.lastPicture)
            steps.wait(Pause.darkness, raw: raw)
        case Self.lastStep: steps.reset()
        case Self.skipStep: cover(screen)
        case Self.skipStep + 1: steps.set(.main, to: 48)
        default:
            timer.stop()
            effects += [.fade(.reveals), .leave]
        }
    }

    /// Event_ScreenFadeCmd with ScreenFadeCmd_Auto.
    private mutating func cover(_ screen: BlackScreen) {
        if steps.command == 0 {
            effects.append(.fade(.covers))
            steps.increment(.command)
        } else if screen.isBlack {
            steps.increment()
        }
    }

    private mutating func play(
        _ raw: Int, rate: Int, _ range: ClosedRange<Int>, clamps: Bool = true, continues: Bool = false
    ) {
        if timer.advance(raw: raw, rate: rate, over: range, clamps: clamps) && continues { steps.increment() }
    }

    private mutating func say(_ message: Int, raw: Int, isVoiced: Bool = true) {
        let line = speech.say(message, raw: raw, isVoiced: isVoiced)
        if line.stopsVoice { effects.append(.stopVoice) }
        if let voice = line.voice { effects.append(.speak(voice)) }
        if line.isOver { steps.increment() }
    }

    // MARK: - Picture

    /// Puts the camera and everybody where the track has them.
    private mutating func arrange() {
        shot = track.shot(at: timer.time)
        if let hero = track.place(of: "HERO", at: timer.time) { place = hero }
        if cybil?.isVisible == true, let her = track.place(of: "SIBYL", at: timer.time) { cybil?.place = her }
    }

    private mutating func animate(seconds: Double) {
        let own = harry.advance(seconds: seconds)
        for cue in own.sounds {
            noises.append(
                SceneNoise(source: .sound(cue), position: place.position, volume: Self.harryVolume, fades: false))
        }
        if own.hasStepped {
            noises.append(SceneNoise(source: .harryStep, position: place.position, volume: Self.harryVolume))
        }

        guard var her = cybil else { return }

        let point = her.place.position
        let noise = her.advance(seconds: seconds)
        cybil = her
        noises += noise.sounds.map {
            SceneNoise(source: .sound($0), position: point, volume: Cybil.soundVolume)
        }
        if noise.hasStepped { noises.append(SceneNoise(source: .cybilStep, position: point, volume: Cybil.stepVolume)) }
    }
}
