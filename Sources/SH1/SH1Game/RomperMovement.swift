import SH1Assets

extension RomperControl {
    /// Return the native Q12 displacement. Landing and pinning preserve
    /// the jump heading even as the visible body turns toward the player.
    mutating func travel(delta: Int, gravity: Int) -> Vector {
        fallSpeed += gravity
        let along = clock.motion == .land || clock.motion == .pin ? heading : yaw
        let offset = EnemyStride.offset(speed: speed, delta: delta, along: along) &+ extra
        extra = .zero
        return [offset.x, (delta * fallSpeed) >> 12, offset.y]
    }

    mutating func integrate(at p: Vector, move: CombatMove, playerHeight: Int, delta: Int) -> Vector {
        var next = p &+ move.offset
        if control != .pin && p.y <= move.height { abovePlayer = false }
        if abovePlayer && control != .pin {
            next.y = max(move.height, p.y - ((delta * 614) >> 12))
            fallSpeed = 0
        } else {
            let floor = abovePlayer ? playerHeight : move.height
            if next.y > floor {
                next.y = floor
                fallSpeed = 0
            }
        }
        yaw = GroanerMovement.signed(yaw)
        return next
    }
}
