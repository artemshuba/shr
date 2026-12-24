import SHCore

/// The resort area, MAP5_S01.
struct ResortMusic: MusicRule {
    private static let waterLayer = 4
    /// Q12, 32 meters, and Q12 of depth for each step of the volume.
    private static let farthest = MusicCue.fade(32) - 1, step = MusicCue.fade(0.5)
    /// By room.
    static let rooms = [0, 22, 22, 26, 26, 30, 30, 30, 30, 18, 18, 18, 0, 0]

    private var wave = MusicWave()
    private var limits = [128, 128, 128, 128, 128, 0, 0, 0]

    mutating func cue(in scene: inout MusicScene) -> MusicCue {
        let depth = min(Self.farthest, max(0, Self.depth(at: scene.position, room: scene.room)))
        let swell = wave.next(elapsed: scene.elapsed, base: MusicCue.fade(2)) / 2
        limits[Self.waterLayer] = ((depth * swell) >> 12) / Self.step
        return MusicCue(MusicFlags(rawValue: Self.rooms[scene.room]), fadeSpeed: MusicCue.fade(0.2), limits: limits)
    }

    /// How far Harry has gone towards the lake, in Q12.
    private static func depth(at position: SIMD3<Int>, room: Int) -> Int {
        let x = position.x, z = position.z
        guard room != 10 else { return min(x + MusicCue.fade(150), MusicCue.fade(-25) - z) / 2 }
        guard z <= MusicCue.fade(-120) else { return min(x - MusicCue.fade(16), MusicCue.fade(-48) - z) }

        return max(x > 0 ? x - MusicCue.fade(16) : MusicCue.fade(-52) - x, MusicCue.fade(-144) - z)
    }
}
