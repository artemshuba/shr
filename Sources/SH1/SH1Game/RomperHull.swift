import SH1Assets

typealias RomperPlayback = EnemyPlayback<RomperMotion>

/// Romper_CollisionUpdate runs before animation. A status change here
/// selects the new box while the rendered pose can still be blending.
struct RomperHull: Sendable {
    let shape: EnemyShape
    let keepsAttack: Bool

    init(_ clock: RomperPlayback, assets: RomperAssets) {
        self.init(clock.motion, active: clock.active, frame: clock.frame, fraction: clock.time & 4095, assets: assets)
    }

    init(_ motion: RomperMotion, active: Bool, frame: Int, fraction: Int, assets: RomperAssets) {
        keepsAttack = motion == .leap
        let pair: (Int, Int)
        var radius: Int?
        switch motion {
        case .leap where active:
            let i = frame - 2
            pair = (1 + min(i, 4), 1 + min(i + 1, 4))
        case .land, .pin: pair = (6, 6)
        case .miss where active:
            let i = frame - 15
            pair = (7 + i, 8 + i)
        case .pivotRight where active:
            let i = frame - 39
            pair = (13 + i, 14 + i)
        case .pivotLeft where active:
            let i = frame - 50
            pair = (24 + i, 25 + i)
        case .collapse, .prone, .down: pair = (39, 39)
        case .tumble:
            let i = frame - 93
            pair = active ? (35 + min(i, 4), 35 + min(i + 1, 4)) : (35, 35)
        case .crouch where active:
            let i = frame - 100
            pair = (40 + i, 40 + (i + 1) % 9)
        case .run where active:
            let i = frame - 109
            pair = (49 + i, 49 + (i + 1) % 22)
        case .creep where active: pair = (83, 83)
        case .walk where active:
            func row(_ n: Int) -> Int { 71 + n - (n > 0 ? 1 : 0) - n / 4 }
            let i = frame - 147
            pair = (row(i), row((i + 1) % 16))
        case .release where active:
            pair = (12, 12)
            radius = ((frame - 61) * 4096 + fraction) / 100
        default: pair = (0, 0)
        }
        shape = assets.shape(pair.0, pair.1, fraction: fraction, radius: radius)
    }
}
