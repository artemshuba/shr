import SH1Assets

/// MapEvent_CutsceneCybilDeath of MAP6_S04: Harry holds Cybil, who has died, and the camera goes away from them.
struct CybilDeathScene: Sendable {
    /// What the scene asks for on a tick.
    enum Effect: Equatable, Sendable {
        /// The merry-go-round stands still. The picture is black.
        case begins
        /// The picture comes up from black.
        case reveals
        /// The scene has nothing more to show.
        case fades
        case leaves
    }

    private enum Phase { case beginning, revealing, playing, fading }

    /// The part of the track that the scene shows. It never gets to the pictures before, which begin at 96.
    private static let pictures = 131...195
    /// Pictures a second in Q12.
    private static let rate = 40960
    private static let harryClip = SceneClip(
        keys: CarouselFinale.heroFrames, rate: 10, blendRate: SceneClip.usualBlend)
    /// How much of the picture turns black in a second.
    static let fadeSpeed = 0.5

    private let finale: CarouselFinale
    private var phase = Phase.beginning
    private var timer = SceneTimer()
    /// Q12 seconds since the first picture.
    private var time = 0
    private var harry = SceneFigure(.idles)

    /// Nil before the first picture.
    private(set) var shot: SceneTrack.Shot?
    private(set) var harryPlace = SceneTrack.Place.origin, cybilPlace = SceneTrack.Place.origin
    /// The light, and the point that it shines at.
    private(set) var lamp = SceneTrack.Place.origin, litPlace = SceneTrack.Place.origin

    init(_ finale: CarouselFinale) { self.finale = finale }

    /// - Parameters:
    ///   - isSkipped: Whether the player has seen enough.
    ///   - isBlack: Whether nothing of the picture is left.
    mutating func tick(raw: Int, isSkipped: Bool, isBlack: Bool, player: inout TownPlayer) -> Effect? {
        let effect = advance(raw: raw, isSkipped: isSkipped, isBlack: isBlack)
        guard phase == .playing || phase == .fading else { return effect }

        arrange()
        _ = harry.advance(seconds: Double(raw) / 4096)
        player.stage(at: harryPlace.position, facing: harryPlace.yaw, sample: harry.sample, blend: harry.blend)
        return effect
    }

    private mutating func advance(raw: Int, isSkipped: Bool, isBlack: Bool) -> Effect? {
        switch phase {
        case .beginning:
            phase = .revealing
            return .begins
        case .revealing:
            phase = .playing
            harry.play(Self.harryClip)
            timer.set(to: Self.pictures.lowerBound)
            return .reveals
        case .playing:
            _ = timer.advance(raw: raw, rate: Self.rate, over: Self.pictures, clamps: false)
            time += raw
            guard isSkipped || Double(time) > finale.duration * 4096 else { return nil }

            phase = .fading
            return .fades
        case .fading: return isBlack ? .leaves : nil
        }
    }

    private mutating func arrange() {
        let track = finale.track, now = timer.time
        shot = track.shot(at: now)
        harryPlace = track.place(of: "HERO", at: now) ?? harryPlace
        cybilPlace = track.place(of: "MSB", at: now) ?? cybilPlace
        lamp = track.place(of: "LIGHT", at: now) ?? lamp
        litPlace = track.place(of: "L_INT", at: now) ?? litPlace
    }
}
