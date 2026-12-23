import SH1Assets

/// How JACK moves when he is hit: a pivot to either side in control 6 and
/// the fall in control 7.
extension RomperControl {
    /// A light hit breaks the stride to the side of the leading foot. On the
    /// ground, in a jump or during another pivot JACK does not react.
    mutating func flinch() {
        switch clock.motion {
        case .run:
            // The link into the run counts as its first key.
            let key = clock.active ? clock.frame - 109 : 0
            switch key {
            case 1...6: clock.redirect(.turnLeft)
            case 7...10: pivot(.pivotLeft)
            case 11...17: clock.redirect(.turnRight)
            default: pivot(.pivotRight)
            }
        case .walk:
            let key = clock.active ? clock.frame - 147 : 0
            pivot((2...9).contains(key) ? .pivotLeft : .pivotRight)
        case .crouch, .creep: pivot(.pivotRight)
        default: break
        }
    }

    /// Romper_Control_6. Both sides use the rate of the right pivot.
    mutating func recoil(delta: Int, assets: RomperAssets) {
        speed = max(0, speed - delta * 15)
        guard clock.motion == .pivotRight || clock.motion == .pivotLeft else { return }

        // 0.6 m over its 10 keys.
        lunge(rate: assets.tracks[.pivotRight].rate, distance: 2457, keys: 10, delta: delta)
    }

    /// The motion of Romper_Control_7.
    mutating func slide(delta: Int, assets: RomperAssets) {
        slow(delta: delta)
        let tipping = clock.motion == .tumble && !clock.active
        guard tipping || (93...96).contains(clock.frame) else { return }

        // 1.4 m over 7 keys.
        lunge(rate: assets.tracks[.tumble].rate, distance: 5734, keys: 7, delta: delta)
    }

    private mutating func pivot(_ motion: RomperMotion) {
        control = .recoil
        clock.link(motion)
    }

    /// Moves by the share of `distance` that the clip covers in this step.
    private mutating func lunge(rate: Int, distance: Int, keys: Int, delta: Int) {
        let step = (((rate * delta) >> 12) * distance) / (keys * 4096)
        extra = GroanerMovement.offset(step, along: yaw)
    }
}
