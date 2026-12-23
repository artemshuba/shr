import SH1Assets

extension RomperControl {
    mutating func travel(delta: Int, gravity: Int) -> Vector {
        fallSpeed += gravity
        let along = clock.motion == .land || clock.motion == .pin ? heading : yaw
        let distance = (speed * delta) >> 12
        let shift = abs(distance) > 32767 ? 2 : 0
        func step(_ angle: Int) -> Int {
            let v = CombatAngles.sine(angle) >> shift
            return (((distance >> shift) * v) >> 12) << (shift*2)
        }
        let offset = SIMD2(step(along),step(along+1024)) &+ extra
        extra = .zero
        return [offset.x,(delta*fallSpeed) >> 12,offset.y]
    }

    mutating func integrate(at p: Vector, move: CombatMove, playerHeight: Int, delta: Int) -> Vector {
        var next = p &+ move.offset
        if control != 10 && p.y <= move.height { abovePlayer = false }
        if abovePlayer && control != 10 {
            next.y = max(move.height,p.y - ((delta * 614) >> 12))
            fallSpeed = 0
        } else {
            let floor = abovePlayer ? playerHeight : move.height
            if next.y > floor { next.y = floor; fallSpeed = 0 }
        }
        yaw = GroanerMovement.signed(yaw)
        return next
    }
}
