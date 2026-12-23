import SH1Assets
import simd

/// How dark the alley has become. func_800DCC54 runs from the gate until flag 16.
package struct Darkness: Sendable {
    /// The system state around Map_WorldObjectsUpdate.
    enum Pace: Sendable {
        case gameplay
        /// A callback owns the tick. The world goes on around it.
        case callback
        /// SysState_ReadMessage_Update holds g_DeltaTime at zero.
        case frozen
    }

    /// All of them start sound 1359. An earlier siren plays on under a later one.
    package enum Cue: Sendable {
        case begins, deepens
        /// The scene in the courtyard, once the dark is complete.
        case nightmare
    }

    private enum Flag {
        static let entered = 13, secondRoom = 14, nearlyDark = 15, dark = 16, rains = 18
    }

    /// Q12 percent, as in the original.
    private static let full = 100 << 12
    private static let nearlyDark = 80 << 12
    private static let secondRoom = 60 << 12
    /// Percent per second once the flag at 80 is set.
    private static let rate = 9
    /// The courtyard table counts only beyond this X.
    private static let courtyardLimit: Float = -200

    private(set) var progress = 0
    private var hasBegun = false

    /// The blend from the street's light to the dark one.
    var weight: Float { Float(min(progress, Self.full)) / Float(Self.full) }
    /// WorldEnvFlag_Dark. func_8003F838 takes the flags of the new light from the middle of the blend on.
    var isDark: Bool { progress * 2 >= Self.full }

    mutating func update(
        raw: Int, pace: Pace, at point: SIMD2<Float>, path: DarknessPath, events: inout EventDispatcher
    ) -> Cue? {
        guard events.flags.contains(Flag.entered), !events.flags.contains(Flag.dark) else { return nil }

        var cue: Cue?
        if !hasBegun {
            hasBegun = true
            cue = .begins
        }

        if events.flags.contains(Flag.secondRoom) {
            if !events.flags.contains(Flag.rains) {
                events.setFlag(Flag.rains)
                progress = Self.secondRoom
                cue = .deepens
            }
            deepen(raw: raw, pace: pace, at: point, path: path, isNearlyDark: events.flags.contains(Flag.nearlyDark))
        } else {
            progress = Self.nearest(to: point, on: path.alley)
        }

        if progress >= Self.nearlyDark { events.setFlag(Flag.nearlyDark) }
        if progress >= Self.full { events.setFlag(Flag.dark) }
        return cue
    }

    /// func_800DCF38. The way never leads back here, and past the second flag only time counts.
    private mutating func deepen(
        raw: Int, pace: Pace, at point: SIMD2<Float>, path: DarknessPath, isNearlyDark: Bool
    ) {
        if isNearlyDark {
            progress += pace == .frozen ? 0 : Self.rate * raw
        } else if pace != .callback, point.x < Self.courtyardLimit {
            progress = max(progress, Self.secondRoom + Self.nearest(to: point, on: path.courtyard))
        }
    }

    /// The progress at the nearest point of the path. The first of two equally near segments counts.
    private static func nearest(to point: SIMD2<Float>, on path: [DarknessPath.Point]) -> Int {
        let position = SIMD2(Double(point.x), Double(-point.y)) * 4096
        var best = (distance: Double.infinity, progress: 0.0)
        for (start, end) in zip(path, path.dropFirst()) {
            let a = SIMD2(Double(start.x), Double(start.z)), along = SIMD2(Double(end.x), Double(end.z)) - a
            let share = simd_clamp(simd_dot(position - a, along) / simd_length_squared(along), 0, 1)
            let distance = simd_distance(position, a + along * share)
            guard distance < best.distance else { continue }

            best = (distance, Double(start.progress) + Double(end.progress - start.progress) * share)
        }
        return Int(best.progress)
    }
}
