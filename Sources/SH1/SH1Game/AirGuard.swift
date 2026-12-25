import SH1Assets

/// The birds that stay around their post: controls 3, 5, 19 and 34.
extension AirScreamer {
    /// Distances that a guard keeps from its post, Q12.
    private struct Beat {
        let near, far: Int
    }

    /// How a guard's ``patrolLeg(_:field:random:)`` differs from the one of a roaming bird.
    private static let guardTime = 24576, guardArrival = 2048

    /// Control 3. A bird that waits reacts to noise first and to Harry once it sees them.
    mutating func wait(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        if step == 0 {
            forwardPoint(409, yaw: yaw, flying: false, field: field, random: &random)
            step = 1
        }

        let drive = facePoint(.standBite, field, still: true)
        guard !damaged(.standBite, field: field, multiplier: 4096, delta: delta) else { return drive }

        if sense.visible {
            if mode != 0 || sense.threat >= 8192 {
                change(.groundPursue)
                hasDetectedPlayer = true
                voice.call()
            }
        } else if movement.blocked {
            change(.groundInvestigate)
        }

        return drive
    }

    // sharedFunc_800DDE14, 800DE7E0 and 800DECC4. Halfway back to the post, and somewhere around that point.
    mutating func beginGuarding(_ kind: AirAttack, post: Vector, field: AirField, random: inout CombatRandom) {
        let beat =
            switch kind {
            case .standBite: alert ? Beat(near: 12288, far: 20480) : Beat(near: 8192, far: 16384)
            case .hoverBite: alert ? Beat(near: 16384, far: 24576) : Beat(near: 12288, far: 20480)
            case .scratch: alert ? Beat(near: 20480, far: 32768) : Beat(near: 16384, far: 24576)
            }
        let offset = positionQ12 &- post
        let heading = AirField.angle(offset) + (((random.randomQ12(.steering) - 2048) * 1365) >> 12)
        let middle = post &+ AirField.offset((AirField.length(offset) - beat.near) / 2, heading)
        wander(beat.far, around: middle, flying: kind != .standBite, field: field, random: &random)
        if kind == .scratch { timer = 20480 }
        step = 1
    }

    /// Steps 1 and 2 of controls 5 and 19.
    mutating func guardLeg(_ kind: AirAttack, field: AirField, random: inout CombatRandom) {
        let ground = kind == .standBite
        let start = step == 1
        if start {
            timer = Self.guardTime
            step = 2
        }

        let lift = ground ? drop(field, random: &random) : (landed(field) ? 2 : 0)
        if lift != 0 {
            step = lift + 1
        } else if (remaining < Self.guardArrival && abs(angle(target)) <= 56) || movement.blocked {
            step = 0
        } else if timer == 0 {
            step = 1
        } else if start {
            if canLaunch(field, random: &random) && remaining > 24576 {
                step = 5
            } else if ground {
                if canHover(field) && abs(target.y - positionQ12.y) > 4096 { step = 3 }
            } else if field.landable(positionQ12) && remaining < 8192 && random.randomQ12(.decision) < 2048 {
                step = 3
            }
        }
    }
}

extension AirScreamer {
    /// Chances that a leader calls a helper, Q12: before its attack and after an injury.
    static let attackHelp = 2457, injuryHelp = 2867

    // sharedFunc_800DD13C. No map has room for so many birds that it would refuse.
    mutating func callHelp(_ chance: Int, random: inout CombatRandom) {
        if random.randomQ12(.decision) <= chance { callsHelp = true }
    }
}
