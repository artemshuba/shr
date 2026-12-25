import SH1Assets

/// A bird that eats from the ground: control 9. Two rows of the later town begin with it.
extension AirScreamer {
    /// It leaves after this long, Q12 seconds.
    private static let mealTime = 56 * 4096
    /// A bite falls due whenever another one of these has passed.
    private static let bitePause = 8 * 4096
    /// A bite brings the end of the meal closer by a random part of this many seconds.
    private static let biteCost = 12
    private static let lastBite = 7, biting = 8
    /// How far ahead it looks for the ground, Q12.
    private static let reach = 409
    /// Harry is heard from this far, Q12, whatever the difficulty.
    private static let hearing = 10 * 4096
    /// ``mode`` after something has disturbed it.
    private static let disturbed = 3
    /// A bird with ``mode`` 0 only attacks a Harry who is this much of a threat, Q12.
    private static let threat = 2 * 4096

    mutating func feed(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        let isStill = clock.active, isFull = eat(field, delta: delta, random: &random)
        let drive = facePoint(.standBite, field, still: true)
        guard !damaged(.standBite, field: field, multiplier: 4096, delta: delta) else { return drive }

        if isFull {
            clock.link(.standing)
            change(.groundDisengage)
            crossOff(random: &random)
        } else if isStill {
            notice(field)
        }

        return drive
    }

    /// - Returns: Whether the meal is over.
    private mutating func eat(_ field: AirField, delta: Int, random: inout CombatRandom) -> Bool {
        let isUpright = clock.motion == .biteEnd && clock.active
        switch step {
        case 0:
            forwardPoint(Self.reach, yaw: yaw, flying: false, field: field, random: &random)
            step = Self.lastBite
            timer = Self.mealTime
        case Self.biting:
            // The meal does not get shorter while the bird bites.
            timer += delta
            if isUpright {
                timer = max(0, timer - random.randomQ12(.decision) * Self.biteCost)
                step = timer / Self.bitePause + 1
            }
        default:
            if timer == 0 { return true }

            if (step - 1) * Self.bitePause >= timer && isUpright {
                clock.link(.biteStart)
                step = Self.biting
                voice.cry()
            }
        }

        return false
    }

    private mutating func notice(_ field: AirField) {
        if sense.visible {
            guard mode != 0 || sense.threat >= Self.threat else { return }

            change(.groundPursue)
            hasDetectedPlayer = true
            voice.call()
        } else if movement.blocked || sense.nearby || field.noise << 8 > Self.hearing {
            change(.groundInvestigate)
        } else {
            return
        }

        clock.link(.standing)
        mode = Self.disturbed
    }
}
