import SH1Assets
import simd

/// `func_800E3244` of MAP6_S04. Harry splashes the Aglaophotis over Cybil, the parasite leaves her, and he kills it.
///
/// The steps keep the numbers of the original. One that falls through runs the next one on the same tick.
struct CybilRescueScene: Sendable {
    /// What the scene asks of the world.
    enum Effect: Equatable, Sendable {
        /// Harry has lost his controls, and the parasite its host.
        case begins
        case directs(MonsterCybilControl.Phase)
        case setFlag(Int)
        case speak(Int)
        /// SD_Call(19).
        case stopVoice
        /// The parasite comes out, at ``CybilRescueScene/parasitePlace``.
        case spawnsParasite
        case dissolvesParasite, clearsParasite
        /// Its voice follows it, or ends.
        case tunesParasite(at: SIMD3<Float>), silencesParasite
        /// Harry's foot is on it.
        case hurtsParasite
        /// The two are gone, and the merry-go-round turns without them.
        case empties
        case fade(BlackScreen.Fade, speed: Double)
        case leave
    }

    /// Where the light is and where it shines.
    struct Lamp: Sendable {
        let position, direction: SIMD3<Float>
        let intensity: Int
        /// LensFlare_LensFlareEnable
        let hasFlare: Bool
    }

    /// The steps that can be skipped, the fades between them that cannot, and where a skip leads.
    private static let skippable = 2..<27, fades = [20, 22], skipStep = 28
    /// Those where the camera goes around.
    private static let orbiting = 22...27
    /// Pictures a second in Q12.
    private static let usualRate = 40960, slowRate = 20480
    /// The pictures of the track that the liquid leaves the bottle in, without the first and the last.
    private static let pouring = 6...8
    /// Harry calls her name from here on.
    private static let callPicture = 219
    /// The parasite is heard until here.
    private static let lastSqueal = 202
    /// `g_SysWork.lightIntensity`, Q12.
    private static let nearLight = 2048, farLight = 1472
    /// How much of the picture turns black or comes back in a second.
    private static let slowFade = 1.0, lastFade = 0.8
    /// Harry's own sounds and steps, Q8(0.25), and the parasite's, Q8(0.125).
    private static let harryVolume = 64
    static let parasiteVolume = 32
    /// Chara_Spawn puts the parasite here before the track has it.
    private static let spawnPoint = SIMD3<Float>(20, 0, -100)
    /// The picture that ends the part with the two of them.
    private static let lastPicture = 243

    private let track: SceneTrack
    private var speech: SceneSpeech
    private var steps = EventSteps()
    private var timer = SceneTimer()
    private var harry = SceneFigure(.idles)
    /// Whether the two are still in the picture.
    private(set) var isEmpty = false
    /// The smoke that rises from Cybil and then from the parasite.
    private(set) var fumes = ParasiteFumes()
    /// Whether the last tick has let the smoke follow its source.
    private(set) var tracksFumes = false

    /// What the last tick asked for.
    private(set) var effects = [Effect]()
    private(set) var noises = [SceneNoise]()
    /// The camera, the light and everybody's place for this picture. The last ones stay when the timer stops.
    private(set) var shot: SceneTrack.Shot
    private(set) var lamp: Lamp
    private(set) var harryPlace: SceneTrack.Place
    private(set) var cybilPlace = SceneTrack.Place.origin, parasitePlace = SceneTrack.Place.origin

    /// sysStateSteps[0]
    var stepNumber: Int { steps.main }
    /// g_Cutscene_Timer
    var time: Int { timer.time }
    var harryClip: SceneClip { harry.clip }
    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }
    /// Whether Harry has the bottle in his hand.
    var showsBottle: Bool { harry.clip.keys == SceneClip.drawsBottle.keys && harry.key < SceneClip.bottleEnd }
    /// `func_800E73B4`
    var isPouring: Bool {
        steps.main == 2 && timer.time > SceneTimer.pictures(Self.pouring.lowerBound)
            && timer.time < SceneTimer.pictures(Self.pouring.upperBound)
    }
    /// `func_800E74C4`: the levels of 31 that the channels of the picture lose.
    var lostLevels: SIMD3<Int> { Self.orbiting.contains(steps.main) ? [0, 1, 6] : .zero }

    init(_ rescue: CarouselRescue) {
        track = rescue.track
        speech = SceneSpeech(rescue.messages, first: CarouselRescue.lines.lowerBound)
        shot = track.shot(at: 0)
        harryPlace = track.place(of: "HERO", at: 0) ?? .origin
        lamp = Lamp(position: .zero, direction: [0, -1, 0], intensity: Self.nearLight, hasFlare: true)
        arrange()
    }

    /// Where Harry is after the scene, also when the player has not seen all of it.
    static func end(of rescue: CarouselRescue) -> SceneTrack.Place? {
        rescue.track.place(of: "HERO", at: SceneTimer.pictures(lastPicture))
    }

    mutating func completeLine() { speech.completeLine() }

    /// - Parameters:
    ///   - raw: Q12 seconds.
    ///   - skip: Whether the player has asked to skip the scene.
    ///   - screen: The black that the scene fades in and out.
    ///   - angle: How far the merry-go-round has turned.
    ///   - voices: What the voices do. Nil for a host that does not wait for them.
    mutating func tick(
        raw: Int, skip: Bool, screen: BlackScreen, angle: Int, voices: VoiceStream.State?, player: inout TownPlayer
    ) {
        speech.voice = voices
        effects = []
        noises = []
        tracksFumes = false
        if skip, Self.skippable.contains(steps.main), !Self.fades.contains(steps.main) {
            speech.stop()
            steps.set(.main, to: Self.skipStep)
        }

        switch steps.main {
        case 0..<6: splash(raw: raw)
        case 6..<12: free(raw: raw)
        case 12..<16: stamp(raw: raw)
        case 16..<20: call(raw: raw)
        default: talk(raw: raw, screen: screen)
        }
        if Self.orbiting.contains(steps.main) { orbit(angle) }
        if timer.time > 0 { arrange() }
        animate(seconds: Double(raw) / 4096)
        player.stage(at: harryPlace.position, facing: harryPlace.yaw, sample: harry.sample, blend: harry.blend)
    }

    /// `func_800E7944`, and the smoke of env_effects.c after it.
    ///
    /// - Parameter source: Where the smoke comes from now.
    mutating func advanceFumes(_ step: CombatStep, from source: SIMD3<Int>?, random: inout CombatRandom) {
        fumes.update(step, at: tracksFumes ? source : nil, random: &random)
    }

    /// Lets the smoke begin where Cybil is.
    mutating func startFumes(at point: SIMD3<Int>) { fumes.start(at: point) }

    // MARK: - Steps

    /// Steps 0 to 5. He takes the bottle out.
    private mutating func splash(raw: Int) {
        switch steps.main {
        case 0:
            timer.set(to: 0)
            effects.append(.begins)
            steps.increment()
            fallthrough
        case 1:
            harry.play(.drawsBottle)
            effects.append(.directs(.recoils))
            steps.increment()
            fallthrough
        case 2: play(raw, rate: Self.usualRate, 0...24)
        case 3:
            steps.increment()
            fallthrough
        case 4:
            harry.play(.pours)
            steps.increment()
            fallthrough
        default: play(raw, rate: Self.usualRate, 25...58)
        }
    }

    /// Steps 6 to 11. The parasite comes out of Cybil's back, and Harry goes up to it.
    private mutating func free(raw: Int) {
        switch steps.main {
        case 6:
            timer.set(to: 59)
            harry.play(.retreats)
            effects += [.directs(.suffers), .setFlag(CarouselFlag.parasiteLeaves), .speak(CarouselRescue.cry)]
            steps.increment()
            fallthrough
        case 7:
            play(raw, rate: Self.usualRate, 59...139)
            tracksFumes = true
        case 8:
            effects.append(.spawnsParasite)
            parasitePlace = SceneTrack.Place(position: Self.spawnPoint, yaw: 0, pitch: 0)
            for cue in [StorySounds.Cue.parasiteCry, .parasite] {
                noises.append(
                    SceneNoise(source: .sound(cue), position: Self.spawnPoint, volume: Self.parasiteVolume))
            }
            fumes.move(to: .parasite)
            steps.increment()
            fallthrough
        case 9:
            play(raw, rate: Self.usualRate, 140...183)
            effects.append(.tunesParasite(at: parasitePlace.position))
            tracksFumes = true
        case 10:
            effects.append(.stopVoice)
            timer.set(to: 186)
            harry.play(.approaches)
            fumes.stop()
            steps.increment()
            fallthrough
        default:
            play(raw, rate: Self.slowRate, 186...193)
            effects.append(.tunesParasite(at: parasitePlace.position))
        }
    }

    /// Steps 12 to 15. Harry stamps on the parasite and runs to Cybil.
    private mutating func stamp(raw: Int) {
        switch steps.main {
        case 12:
            timer.set(to: 195)
            effects.append(.dissolvesParasite)
            harry.play(.stamps)
            steps.increment()
            fallthrough
        case 13:
            let squeals = timer.time < SceneTimer.pictures(Self.lastSqueal)
            effects.append(squeals ? .tunesParasite(at: parasitePlace.position) : .silencesParasite)
            play(raw, rate: Self.usualRate, 195...213)
        case 14:
            timer.set(to: 216)
            effects.append(.clearsParasite)
            harry.play(.kneels)
            steps.increment()
            fallthrough
        default:
            play(raw, rate: Self.usualRate, 216...Self.lastPicture)
            if timer.time >= SceneTimer.pictures(Self.callPicture) { say(18, raw: raw) }
        }
    }

    /// Steps 16 to 19. "Cybil!"
    private mutating func call(raw: Int) {
        switch steps.main {
        case 16:
            // Another message takes the place of the one that is on.
            speech.stop()
            steps.increment()
            fallthrough
        case 17: say(19, raw: raw)
        case 18:
            say(20, raw: raw)
            if steps.main != 18 { effects.append(.directs(.collapses)) }
        default: say(21, raw: raw)
        }
    }

    /// Steps 20 to 29. The two of them talk out of the picture.
    private mutating func talk(raw: Int, screen: BlackScreen) {
        switch steps.main {
        case 20: fade(.covers, speed: Self.slowFade, screen)
        case 21:
            isEmpty = true
            effects.append(.empties)
            timer.stop()
            steps.increment()
            fallthrough
        case 22: fade(.reveals, speed: Self.slowFade, screen)
        case 23: say(23, raw: raw)
        case 24: say(29, raw: raw)
        case 25: say(35, raw: raw)
        case 26: say(37, raw: raw)
        case 27:
            effects.append(.stopVoice)
            fade(.covers, speed: Self.lastFade, screen)
        case Self.skipStep:
            effects.append(.stopVoice)
            fade(.covers, speed: BlackScreen.usualSpeed, screen)
        default:
            fumes.stop()
            timer.stop()
            effects.append(.leave)
        }
    }

    // MARK: - Commands of the original

    /// Event_ScreenFadeCmd with ScreenFadeCmd_Auto.
    private mutating func fade(_ fade: BlackScreen.Fade, speed: Double, _ screen: BlackScreen) {
        if steps.command == 0 {
            effects.append(.fade(fade, speed: speed))
            steps.increment(.command)
        } else if fade == .covers ? screen.isBlack : screen.isClear {
            steps.increment()
        }
    }

    /// Event_CutsceneTimerAdvance. The timer runs on past the last picture and ends the step.
    private mutating func play(_ raw: Int, rate: Int, _ range: ClosedRange<Int>) {
        if timer.advance(raw: raw, rate: rate, over: range, clamps: false) { steps.increment() }
    }

    /// Event_DisplayMapMsgWithAudio. The voice ends with the text.
    private mutating func say(_ message: Int, raw: Int) {
        let line = speech.say(message, raw: raw)
        if line.stopsVoice { effects.append(.stopVoice) }
        if let voice = line.voice { effects.append(.speak(voice)) }
        if line.isOver { steps.increment() }
    }

    // MARK: - Picture

    /// Puts the camera, the light and everybody where the track has them.
    private mutating func arrange() {
        let now = timer.time
        shot = track.shot(at: now)
        harryPlace = track.place(of: "HERO", at: now) ?? harryPlace
        cybilPlace = track.place(of: "MSB", at: now) ?? cybilPlace
        parasitePlace = track.place(of: "ICU", at: now) ?? parasitePlace
        guard let light = track.place(of: "LIGHT", at: now), let aim = track.place(of: "L_INT", at: now),
            light.position != aim.position
        else { return }

        lamp = Lamp(
            position: light.position, direction: simd_normalize(aim.position - light.position),
            intensity: Self.nearLight, hasFlare: true)
    }

    private mutating func orbit(_ angle: Int) {
        let orbit = RescueOrbit(angle: angle, projection: shot.projection)
        shot = orbit.shot
        lamp = Lamp(
            position: orbit.light.position, direction: orbit.light.direction, intensity: Self.farLight,
            hasFlare: false)
    }

    private mutating func animate(seconds: Double) {
        if harry.clip.keys == SceneClip.kneels.keys, harry.isOver { harry.play(.holds) }
        let noise = harry.advance(seconds: seconds)
        for cue in noise.sounds {
            noises.append(
                SceneNoise(source: .sound(cue), position: harryPlace.position, volume: Self.harryVolume, fades: false))
            if cue == .stamp { effects.append(.hurtsParasite) }
        }
        if noise.hasStepped && !isEmpty {
            noises.append(SceneNoise(source: .harryStep, position: harryPlace.position, volume: Self.harryVolume))
        }
    }
}
