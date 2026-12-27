import SH1Assets

extension AirScreamer {
    /// Tries around Harry, one every 45°.
    private static let circleTries = 8
    /// The distance to Harry, Q12.
    private static let nearestArrival = 19 * 4096, arrivalSpread = 6
    private static let arrivalAltitude = 9011
    /// Tries for the birds that glide in, one every 22.5°.
    private static let glideTries = 16
    private static let glideDistance = 20 * 4096, glideAltitude = 8192
    /// How far ahead a new bird aims, Q12.
    private static let aimDistance = 30 * 4096
    /// Where a bird waits that found no way in, away from Harry on both axes, Q12.
    private static let exile = 50 * 4096
    /// The row of ``AirFrames/drive`` with the speed of a glide.
    private static let glideDrive = 9
    /// Q12 seconds.
    private static let glideTime = 10 * 4096

    /// States 64 to 67 of controls 4, 18 and 33. Puts the bird somewhere around Harry.
    mutating func arrive(
        _ arrival: AirArrival, _ kind: AirAttack, field: AirField, random: inout CombatRandom
    ) {
        switch arrival {
        case .around: arriveAround(kind, field: field, random: &random)
        case .alongStreet: arriveAlongStreet(field, random: &random)
        case .behind: arriveBehind(field, random: &random)
        case .anywhere: arriveAnywhere(field, random: &random)
        }
        step = 1
    }

    // sharedFunc_800DD2C4 and its callers 800DD4A4, 800DD4EC and 800DD534.
    private mutating func arriveAround(_ kind: AirAttack, field: AirField, random: inout CombatRandom) {
        let harry = field.player, altitude = kind == .standBite ? 0 : Self.arrivalAltitude
        let turnsRight = AimOffset.wrap(yaw - AirField.angle(positionQ12 &- harry)) > 0
        let stride = turnsRight == (kind == .scratch) ? -512 : 512
        var heading = yaw + 2048, found = false

        for _ in 0..<Self.circleTries {
            let distance = random.randomQ12(.spawn) * Self.arrivalSpread + Self.nearestArrival
            var point = harry &+ AirField.offset(distance, heading)
            let ground = field.ground(point)
            point.y = min(ground.height, 0) - altitude
            positionQ12 = point
            heading += stride
            if ground.material != 0 && field.isLoaded(point)
                && route(field).probe([harry.x, point.y, harry.z], save: false, random: &random).clear
            {
                found = true
                break
            }
        }
        if !found { positionQ12 = harry &+ [Self.exile, field.lowerLimit * 2 - harry.y, Self.exile] }

        let flying = kind != .standBite
        forwardPoint(Self.aimDistance, yaw: yaw, flying: flying, field: field, random: &random)
        timer = (kind == .standBite ? 15 : kind == .hoverBite ? 12 : 10) * 4096
        if kind == .scratch { movement.forward = frames.drive[Self.glideDrive].speed }
    }

    private mutating func arriveAlongStreet(_ field: AirField, random: inout CombatRandom) {
        let arrival = AirStreetArrival(harry: field.player, facing: field.yaw, spot: positionQ12)
        positionQ12 = arrival.position
        movement.yaw = arrival.yaw
        movement.forward = frames.drive[Self.glideDrive].speed
        timer = Self.glideTime

        let heading = yaw + ((random.randomQ12(.spawn) - 2048) >> 7)
        forwardPoint(Self.aimDistance, yaw: heading, flying: true, field: field, random: &random)
    }

    // sharedFunc_800DD588
    private mutating func arriveBehind(_ field: AirField, random: inout CombatRandom) {
        let stride = random.randomQ12(.spawn) < 2048 ? 256 : -256
        let start = field.yaw + ((random.randomQ12(.spawn) - 2048) >> 5) + 2048
        let headings = (0..<Self.glideTries).map { start + $0 * stride }
            .filter { !(-1024..<1024).contains(AimOffset.wrap(field.yaw - $0)) }
        glideIn(from: headings, fallback: field.lowerLimit * 2, field: field, random: &random)
    }

    // sharedFunc_800DD834
    private mutating func arriveAnywhere(_ field: AirField, random: inout CombatRandom) {
        let start = random.randomQ12(.spawn)
        let headings = (0..<Self.glideTries).map { start + $0 * 4096 / Self.glideTries }
        glideIn(from: headings, fallback: field.lowerLimit, field: field, random: &random)
    }

    private mutating func glideIn(
        from headings: [Int], fallback: Int, field: AirField, random: inout CombatRandom
    ) {
        let harry = field.player
        for heading in headings {
            var point = harry &+ AirField.offset(Self.glideDistance, heading)
            let ground = field.ground(point)
            point.y = ground.height - Self.glideAltitude
            guard point.y >= harry.y - Self.glideAltitude, point.y <= harry.y, point.y >= field.lowerLimit,
                ground.material != 0, field.isLoaded(point)
            else { continue }

            positionQ12 = point
            movement.yaw = heading + ((random.randomQ12(.spawn) - 2048) >> 4) + 2048
            target = point &+ AirField.offset(Self.aimDistance, yaw)
            // The original adds the Z of the direction to the X of the bird.
            target.z += point.x - point.z
            if route(field).probe(target, save: false, random: &random).clear {
                movement.forward = frames.drive[Self.glideDrive].speed
                timer = Self.glideTime
                return
            }
        }
        positionQ12 = [harry.x + Self.exile, fallback, harry.z + Self.exile]
    }
}
