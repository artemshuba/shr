import SHCore

/// The way under the amusement park, MAP6_S03.
///
/// Three layers grow louder as Harry comes closer to its end.
struct OtherSewerMusic: MusicRule {
    /// Of 128, for a layer that is near.
    private static let loudest = 80
    /// Q12 on the axes of the disc.
    private static let hall = SIMD3(MusicCue.fade(23), 0, MusicCue.fade(20)), hallRadius = MusicCue.fade(5)
    private static let nearEnd = MusicCue.fade(64), farEnd = MusicCue.fade(80)
    /// By room.
    static let rooms = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 14, 22, 510, 510, 510, 510, 0]

    private var limits = [128, 128, 255, 96, 96, 80, 80, 80]

    mutating func cue(in scene: inout MusicScene) -> MusicCue {
        guard scene.has(435) else {
            return scene.has(431)
                ? MusicCue(.layers(1, 2), fadeSpeed: MusicCue.fade(0.25), limits: limits)
                : MusicCue(.layers(1), fadeSpeed: MusicCue.fade(0.33), limits: limits)
        }
        guard !scene.has(437) else {
            return MusicCue(.silence, fadeSpeed: MusicCue.fade(0.33), limits: limits)
        }

        moveLimits(in: scene)
        let flags = MusicFlags(rawValue: Self.rooms[scene.room])
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.25), limits: limits)
    }

    private mutating func moveLimits(in scene: MusicScene) {
        switch scene.room {
        case 15, 16: limits.replaceSubrange(5...7, with: [0, 0, 0])
        case 17:
            let distance = scene.position.distance(to: Self.hall) - Self.hallRadius
            limits.replaceSubrange(5...7, with: [Self.volume(at: distance, slope: 3), 0, 0])
        case 18...20:
            let x = scene.position.x
            limits.replaceSubrange(
                5...7,
                with: [
                    Self.loudest, Self.volume(at: Self.nearEnd - x, slope: 3),
                    Self.volume(at: Self.farEnd - x, slope: 5),
                ])
        default: break
        }
    }

    /// `slope` is what each meter takes away.
    private static func volume(at distance: Int, slope: Int) -> Int {
        distance < 0 ? loudest : max(0, loudest - (distance * slope) >> 12)
    }
}
