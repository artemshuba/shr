import SH1Assets

/// LarvalStalker_CollisionUpdate. It runs after playback and reads the status that playback has just left, so a
/// finished row already shows its link. Nothing collides with the volume, but its rays start at its height and
/// its radius tells when it has reached Harry.
enum LarvalStalkerHull {
    /// First rows of the native keyframe tables, in overlay order.
    private enum Row {
        static let trip = 39, idle = 89, walk = 90
    }

    static func shape(
        _ playback: EnemyPlayback<LarvalStalkerMotion>, assets: LarvalStalkerAssets
    ) -> EnemyShape {
        let rows =
            switch playback.motion {
            case .idle: [Row.idle, Row.idle]
            case .walk, .run: [Row.walk, Row.walk]
            case .trip where !playback.active: [Row.trip, Row.trip]
            case .trip: fall(playback.frame - assets.tracks[.trip].keys.lowerBound)
            }
        return assets.shape(rows[0], rows[1], fraction: playback.time & 4095)
    }

    /// The rows of a key and of the next one. It lies still from key 8 to 14, and two later keys repeat a row.
    private static func fall(_ key: Int) -> [Int] {
        guard key >= 15 else { return [Row.trip + min(8, key), Row.trip + min(8, key + 1)] }

        let first = key - 7 - (key >= 23 ? 1 : 0) - (key >= 24 ? 1 : 0)
        let second = key - 6 - (key >= 22 ? 1 : 0) - (key >= 23 ? 1 : 0) - (key >= 33 ? 1 : 0)
        return [Row.trip + first, Row.trip + second]
    }
}
