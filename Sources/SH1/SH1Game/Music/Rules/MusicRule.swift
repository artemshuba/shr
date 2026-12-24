import SHCore

/// How a map picks its song and the layers of it, `bgmEvent` of the map's header.
///
/// EUR maps/common/bgm. The maps of one kind share a rule and its tables, whose places on the disc
/// `MusicRuleTests` checks. The numbers in the rules are event flags, which the original mostly knows by number only.
protocol MusicRule: Sendable {
    /// `Map_BgmSongChange`, for a map whose header names no song. Nil leaves the song as it is.
    mutating func song(in scene: inout MusicScene) -> Int?
    /// `Map_BgmLayersUpdate`, once for each frame.
    mutating func cue(in scene: inout MusicScene) -> MusicCue
}

extension MusicRule {
    mutating func song(in scene: inout MusicScene) -> Int? { nil }
}

extension SIMD3<Int> {
    /// `Math_Distance2dGet` in Q12, which leaves out the height.
    func distance(to other: Self) -> Int {
        let x = other.x - x, z = other.z - z
        return CombatRoot.q12((x * x) >> 12 + (z * z) >> 12)
    }
}
