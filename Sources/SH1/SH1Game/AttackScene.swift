import SH1Assets
import SHCore
import simd

/// MapEvent_AirScreamerIntroCutscene of MAP0_S01. The radio comes on, and the Air Screamer breaks in.
///
/// The steps keep the numbers of the original. One that falls through runs the next one on the same tick.
struct AttackScene: Sendable {
    /// What the scene asks of the world.
    enum Effect: Equatable, Sendable {
        case setFlag(Int)
        case startsRadio
        /// Q8 volume.
        case tunesRadio(Int)
        /// Bgm_CrossfadeToTrack.
        case changesSong
        case speak(Int)
        /// SD_Call(19).
        case stopVoice
        case breaksGlass(GlassPane)
        /// func_800D3AC0. The bird comes on.
        case callsBird
        /// Control is back, and Harry falls on his back.
        case leave
    }

    /// Q12 seconds.
    private enum Pause { static let thought = 2048, radio = 6144 }

    /// Pictures a second.
    private static let turnRate = 15, attackRate = 18
    private static let firstPicture = 26
    /// The step from which on the track moves the bird.
    private static let birdStep = 20
    /// The bird is this far ahead of its place in the track, in metres.
    private static let birdLead: Float = 0.2
    private static let harryVolume = 64
    private static let glassVolume = 128
    private static let radioVolumes = (turned: 0x80, faced: 0xe0)

    private let track: SceneTrack
    private var speech: SceneSpeech
    private var steps = EventSteps()
    private var timer = SceneTimer()
    private var harry = SceneFigure(.idles)

    /// What the last tick asked for.
    private(set) var effects = [Effect]()
    private(set) var noises = [SceneNoise]()
    private(set) var shot: SceneTrack.Shot
    private(set) var place: SceneTrack.Place
    /// Where the track has the bird. Nil while it is left to itself.
    private(set) var bird: SceneTrack.Place?

    var subtitle: String? { speech.subtitle }
    var rollout: TextRollout? { speech.rollout }

    init(_ cafe: CafeTrack) {
        track = cafe.attack
        speech = SceneSpeech(
            CafeTrack.attackMessages.compactMap(cafe.shout), first: CafeTrack.attackMessages.lowerBound)
        timer.set(to: Self.firstPicture)
        shot = cafe.attack.shot(at: timer.time)
        place = cafe.attack.place(of: "HERO", at: timer.time) ?? .origin
    }

    mutating func completeLine() { speech.completeLine() }

    /// - Parameters:
    ///   - raw: Q12 seconds.
    ///   - hasSong: Whether the song of the fight has taken over.
    ///   - voices: What the voices do. Nil for a host that does not wait for them.
    mutating func tick(raw: Int, hasSong: Bool, voices: VoiceStream.State?, player: inout TownPlayer) {
        speech.voice = voices
        effects = []
        noises = []
        let hasStopped = player.speed == 0
        if steps.main < 11 {
            hear(raw: raw, hasSong: hasSong, hasStopped: hasStopped)
        } else {
            face(raw: raw)
        }

        if timer.time >= 0 { arrange() }
        animate(seconds: Double(raw) / 4096)
        player.stage(at: place.position, facing: place.yaw, sample: harry.sample, blend: harry.blend)
    }

    // MARK: - Steps

    /// Steps 0 to 10. "Huh? Radio?"
    private mutating func hear(raw: Int, hasSong: Bool, hasStopped: Bool) {
        switch steps.main {
        case 0:
            effects += [.setFlag(CafeFlag.fights), .startsRadio, .setFlag(CafeFlag.radioNoise), .changesSong]
            steps.increment()
        case 1:
            if hasSong { steps.increment() }
        case 2:
            if hasStopped { steps.increment() } else { steps.wait(MessageScene.stopLimit, raw: raw) }
        case 3:
            harry.play(.startles)
            steps.increment()
            fallthrough
        case 4: play(raw, rate: Self.turnRate, to: 37)
        case 5: say(CafeTrack.attackMessages.lowerBound, raw: raw)
        case 6: steps.wait(Pause.thought, raw: raw)
        case 7: say(CafeTrack.attackMessages.upperBound, raw: raw)
        case 8:
            harry.play(.turnsToRadio)
            steps.increment()
            fallthrough
        case 9: play(raw, rate: Self.turnRate, to: 52)
        default:
            timer.reach(53)
            effects += [.tunesRadio(Self.radioVolumes.turned), .setFlag(CafeFlag.attackStarted)]
            steps.wait(Pause.radio, raw: raw)
        }
    }

    /// Steps 11 to 22. The bird comes through the window.
    private mutating func face(raw: Int) {
        switch steps.main {
        case 11:
            harry.play(.walks)
            steps.increment()
            fallthrough
        case 12: play(raw, rate: Self.turnRate, to: 75)
        case 13:
            harry.play(.faces)
            effects += [.tunesRadio(Self.radioVolumes.faced), .setFlag(CafeFlag.windowBroke)]
            timer.set(to: 76)
            steps.increment()
            fallthrough
        case 14: play(raw, rate: Self.attackRate, to: 115)
        case 15:
            smash(.first, sounds: [.crack])
            fallthrough
        case 16: play(raw, rate: Self.attackRate, to: 146)
        case 17:
            smash(.second, sounds: [.glass, .shards])
            fallthrough
        case 18: play(raw, rate: Self.attackRate, to: 147)
        case 19:
            effects.append(.callsBird)
            steps.increment()
            fallthrough
        case Self.birdStep: play(raw, rate: Self.attackRate, to: 154)
        default:
            timer.stop()
            effects += [.setFlag(CafeFlag.fightBegan), .leave]
        }
    }

    private mutating func smash(_ pane: GlassPane, sounds: [StorySounds.Cue]) {
        effects.append(.breaksGlass(pane))
        noises += sounds.map {
            SceneNoise(source: .sound($0), position: pane.soundSource, volume: Self.glassVolume)
        }
        steps.increment()
    }

    private mutating func play(_ raw: Int, rate: Int, to picture: Int) {
        if timer.advance(raw: raw, rate: rate, to: picture) { steps.increment() }
    }

    private mutating func say(_ message: Int, raw: Int) {
        let line = speech.say(message, raw: raw)
        if line.stopsVoice { effects.append(.stopVoice) }
        if let voice = line.voice { effects.append(.speak(voice)) }
        if line.isOver { steps.increment() }
    }

    // MARK: - Picture

    private mutating func arrange() {
        shot = track.shot(at: timer.time)
        if let hero = track.place(of: "HERO", at: timer.time) { place = hero }
        guard steps.main >= Self.birdStep, let next = track.place(of: "BIRD", at: timer.time) else { return }

        let lead = SIMD3(sin(next.yaw), 0, -cos(next.yaw)) * Self.birdLead
        bird = SceneTrack.Place(position: next.position + lead, yaw: next.yaw, pitch: next.pitch)
    }

    private mutating func animate(seconds: Double) {
        guard harry.advance(seconds: seconds).hasStepped else { return }

        noises.append(SceneNoise(source: .harryStep, position: place.position, volume: Self.harryVolume))
    }
}
