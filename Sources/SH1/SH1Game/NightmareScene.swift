import SH1Assets
import SHCore
import simd

/// MAP0_S00 callback 15. Harry walks up to what hangs in the courtyard, and the picture becomes his own view of it.
struct NightmareScene: Sendable {
    private enum Phase: Sendable {
        case framing, stopping, walking, looking, leaving
    }

    /// The way there, in the scene's axes. Harry turns to the second angle at the end of the original route, but the
    /// call passes zero in its place.
    private static let route: [SIMD2<Float>] = [[-252, -219], [-251, -218.5]]
    private static let finalHeading = 0

    /// Where the camera waits for him.
    private static let waitingEye = SIMD3<Float>(-254.63, 0.77, -219.56)
    /// The part of a turn that it can follow him by in a second. The scene asks for 0.039, but the console drops the
    /// fraction of every picture, which leaves 6 of 4096 units at 25 pictures a second.
    static let limits = {
        var limits = CameraLimits()
        limits.turn.pan.speed = 6 * 25 / 4096
        return limits
    }()
    /// Above his feet, for the camera that follows him.
    private static let chest = SIMD3<Float>(0, 0.6, 0)

    /// The first picture of his view, and the place that he then takes.
    private static let firstEye = SIMD3<Float>(-250.81, 0.32, -218.59)
    private static let firstTarget = SIMD3<Float>(-247.13, 0.56, -217.04)
    private static let viewpoint = SIMD2<Float>(-251.12, -218.56)
    private static let target = SIMD3<Float>(-247.43, 1.0298, -217.34)

    private var phase = Phase.framing
    private var steps = EventSteps()
    private var walk: FootstepMotion?
    private var speech: SceneSpeech
    private var isFirstPicture = true

    /// What the last tick told the camera.
    private(set) var command: CameraCommand?
    /// The voice that this tick asks for, and whether it ends the last one first.
    private(set) var voice: Int?
    private(set) var stopsVoice = false
    /// Whether the camera has taken the place of Harry's eyes.
    private(set) var hidesHarry = false

    var subtitle: String? { phase == .looking ? speech.subtitle : nil }
    var rollout: TextRollout? { phase == .looking ? speech.rollout : nil }

    init(_ track: OpeningTrack) {
        speech = SceneSpeech(track.nightmareMessages, first: OpeningTrack.nightmareMessage)
    }

    /// MapEvent_GreyChildrenSpawn. European discs show Mumblers. They wait without a picture, a body or a voice until
    /// the scene wakes them.
    static func children(
        on collision: TownCollision, difficulty: CombatDifficulty, assets: CombatAssets
    ) -> [any CombatEnemy] {
        // Native X/Z in metres, and where each one looks in units of 1/4096 turn.
        let spots = [(x: -252, z: 223, yaw: 2048), (x: -254, z: 221, yaw: 1536), (x: -259, z: 232, yaw: 0)]
        return spots.map { spot in
            let point = SIMD2(spot.x, spot.z) &* 4096
            return Stalker(
                at: [point.x, collision.streetSurface(point).height, point.y], yaw: spot.yaw, spawn: .relentless,
                difficulty: difficulty, assets: assets.child)
        }
    }

    /// PLAYER_IN_MAP_CHUNK(-7, 6), the half of the courtyard with its door.
    static func isCourtyard(_ point: SIMD2<Float>) -> Bool {
        (-280 ..< -240).contains(point.x) && (-280 ..< -240).contains(point.y)
    }

    mutating func completeLine() { speech.completeLine() }

    /// Returns true when Harry can move again.
    ///
    /// - Parameters:
    ///   - eyes: Where Harry's own eyes are now.
    ///   - voices: What the voices do. Nil for a host that does not wait for them.
    mutating func tick(
        raw: Int, eyes: SIMD3<Float>, voices: VoiceStream.State?, player: inout TownPlayer, collision: TownCollision
    ) -> Bool {
        speech.voice = voices
        command = nil
        voice = nil
        stopsVoice = false
        let seconds = Double(raw) / 4096

        switch phase {
        case .framing:
            stop(seconds, player: &player, collision: collision)
            phase = .stopping
        case .stopping:
            let hasStopped = player.speed == 0
            stop(seconds, player: &player, collision: collision)
            if hasStopped { steps.increment() } else { steps.wait(MessageScene.stopLimit, raw: raw) }
            if steps.main > 0 { phase = .walking }
        case .walking:
            approach(seconds, player: &player, collision: collision)
        case .looking:
            look(raw: raw, from: eyes, player: &player, collision: collision)
        case .leaving:
            hidesHarry = false
            command = .release(cuts: true)
            return true
        }
        return false
    }

    private func stop(_ seconds: Double, player: inout TownPlayer, collision: TownCollision) {
        player.rest(Float(seconds), collision: collision)
    }

    private mutating func approach(_ seconds: Double, player: inout TownPlayer, collision: TownCollision) {
        let cuts = walk == nil
        // The camera reads Harry before this tick moves him.
        command = .slowShot(
            eye: Self.waitingEye, target: player.position + Self.chest, cuts: cuts, limits: Self.limits)
        if walk == nil {
            walk = FootstepMotion(route: Self.route, player: player, finalHeading: Self.finalHeading, gait: .walk)
            walk?.faceRoute(startsWalking: true)
        }

        guard walk?.advance(seconds, player: &player, collision: collision) == true else { return }

        player.place(at: player.groundPosition, facing: player.yaw, collision: collision, blendToIdle: true)
        phase = .looking
    }

    private mutating func look(
        raw: Int, from eyes: SIMD3<Float>, player: inout TownPlayer, collision: TownCollision
    ) {
        if isFirstPicture {
            isFirstPicture = false
            hidesHarry = true
            command = .shot(eye: Self.firstEye, target: Self.firstTarget, cuts: true)
            player.place(at: Self.viewpoint, facing: player.yaw, collision: collision, blendToIdle: true)
        } else {
            command = .shot(eye: eyes, target: Self.target, cuts: false)
            stop(Double(raw) / 4096, player: &player, collision: collision)
        }

        let line = speech.say(OpeningTrack.nightmareMessage, raw: raw)
        voice = line.voice.map { $0 - OpeningTrack.nightmareMessage + OpeningTrack.firstNightmareVoice }
        stopsVoice = line.stopsVoice
        if line.isOver { phase = .leaving }
    }
}
