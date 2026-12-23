import SH1Assets

/// HangedScratcher_CollisionUpdate. field_EE remembers the active row
/// through the next animation link. Several motions hold a collision row
/// for two or three keys while the skeleton keeps moving.
struct ScratcherHull: Sendable {
    /// Collision_MoveOffsetDampen lets this enemy slow others more than the rest do. Q12(0.6).
    private static let slowdown = 2457

    var previous: Int
    var shape: EnemyShape

    init(_ clock: ScratcherPlayback, assets: ScratcherAssets) {
        self.init(
            motion: clock.motion, active: clock.active, frame: clock.frame,
            fraction: clock.active ? clock.time & 4095 : clock.alpha, previous: 0, assets: assets)
    }

    init(
        motion: ScratcherMotion, active: Bool, frame: Int, fraction: Int,
        previous: Int, assets: ScratcherAssets
    ) {
        var tag = previous
        let (first, second) = Self.pair(motion, active: active, frame: frame, previous: &tag)
        self.previous = tag
        shape = assets.shape(first, second, fraction: fraction)
    }

    mutating func update(_ clock: ScratcherPlayback, assets: ScratcherAssets) {
        self = Self(
            motion: clock.motion, active: clock.active, frame: clock.frame,
            fraction: clock.active ? clock.time & 4095 : clock.alpha, previous: previous, assets: assets)
    }

    private static func pair(
        _ motion: ScratcherMotion, active: Bool,
        frame: Int, previous: inout Int
    ) -> (Int, Int) {
        switch motion {
        case .overheadStrike:
            guard active else { return (39, 0) }
            previous = 9
            let i = frame - 98
            return (i, i + 1)
        case .fallingBack:
            guard active else { return (39, 26) }
            previous = 21
            let i = frame - 176
            let first = i - (i >= 12 ? 1 : 0) - (i >= 14 ? 1 : 0)
            let next = i + 1 - (i >= 11 ? 1 : 0) - (i >= 13 ? 1 : 0) - (i >= 14 ? 1 : 0)
            return (26 + first, 26 + next)
        case .downBack, .downHitBack, .deathBack, .deadBack:
            if motion == .downBack && !active && previous == 21 { return (38, 18) }
            if motion == .downHitBack && active { previous = 43 }
            return (18, 18)
        case .overheadRecoil:
            guard active else { return (19, 19) }
            previous = 17
            let i = frame - 154
            let first = i < 7 ? (i < 3 ? i / 2 : 2) : i - 4
            let next = i < 6 ? min(i, 2) : i - 3 - (i == 10 ? 1 : 0)
            return (19 + first, 19 + next)
        case .overheadIdle, .run:
            if motion == .overheadIdle && !active {
                if previous == 9 { return (17, 39) }
                if previous == 17 { return (25, 39) }
            }
            if motion == .run && active { previous = 35 }
            return (39, 39)
        case .drop:
            guard active else { return (39, 40) }
            previous = 33
            let i = 40 + frame - 244
            return (i, i + 1)
        case .downFront, .downHitFront, .deathFront, .deadFront:
            if motion == .downFront && !active && previous == 23 { return (76, 63) }
            if motion == .downHitFront && active { previous = 45 }
            return (63, 63)
        case .groundRecoil, .collapse:
            guard active else { return (64, 64) }
            previous = 19
            let i = frame - 166
            let first = i - (i > 0 ? 1 : 0) - (i >= 4 ? 1 : 0) - (i >= 5 ? 1 : 0)
            let next = i - (i >= 3 ? 1 : 0) - (i >= 4 ? 1 : 0) - (i >= 8 ? 1 : 0)
            return (64 + first, 64 + next)
        case .fallingFront:
            guard active else { return (previous == 31 ? 77 : 69, 70) }
            previous = 23
            let i = frame - 192
            let first = i - (i >= 2 ? 1 : 0) - (i >= 8 ? 1 : 0)
            let next = i + 1 - (i > 0 ? 1 : 0) - (i >= 7 ? 1 : 0) - (i >= 8 ? 1 : 0)
            return (70 + first, 70 + next)
        case .groundIdle, .walk:
            if motion == .groundIdle && !active {
                if previous == 33 { return (62, 77) }
                if previous == 19 { return (69, 77) }
            }
            return (77, 77)
        case .wall, .water, .ceiling, .wallEnd, .waterEnd, .ceilingEnd:
            return (78, 78)
        case .groundStrike:
            guard active else { return (79, 79) }
            let i = 79 + frame - 116
            return (i, min(i + 1, 98))
        }
    }

    func cylinder(at position: SIMD3<Float>, yaw: Int, priority: CollisionPriority = .low) -> ActorCylinder {
        ActorCylinder(position: position, yaw: yaw, shape: shape, priority: priority, slowdown: Self.slowdown)
    }
}
