import SH1Assets

/// Collision_TriggerCeilingHeightGet. A ceiling is a rectangle of the map with a height. A body whose top is above it
/// is pushed away from its edge. The source would also stop the rise of a body inside the rectangle, but it compares
/// the height with a lower limit that no ceiling reaches, so such a body moves as if there were no ceilings.
extension TownCollision {
    /// INTERSECTION_BUFFER, Q12(0.1). The most that one step pushes a body out.
    private static let give = 409
    /// Collision_NearbyTriggersGet counts the ceilings this near to Harry, Q12(16).
    private static let reach = 16 * 4096

    /// Harry's place decides which ceilings of the map there are for any body.
    mutating func gatherCeilings(around player: SIMD2<Int>) {
        nearbyCeilings = ceilings.filter { zone in
            let gap = Self.gap(from: player, to: zone)
            return abs(gap.x) <= Self.reach && abs(gap.y) <= Self.reach
        }
    }

    /// - Parameters:
    ///   - offset: The step in Q12, X and Z with +Y down.
    ///   - center: X and Z of the body.
    ///   - top: The height of its upper end, lifted as for any moving body.
    /// - Returns: The step with the push of the ceilings.
    func deflected(_ offset: SIMD3<Int>, center: SIMD2<Int>, top: Int, radius: Int) -> SIMD3<Int> {
        var step = SIMD2(offset.x, offset.z)
        // The source declares the push outside the loop, so the last one also counts for a ceiling that asks for none.
        var push = SIMD2<Int>.zero

        for zone in nearbyCeilings where top + offset.y < zone.height {
            let ahead = Self.gap(from: center &+ step, to: zone)
            guard max(abs(ahead.x), abs(ahead.y)) < radius else { continue }

            let distance = CombatRoot.length(ahead)
            guard distance < radius else { continue }

            // The body is inside, and that also takes back the push of the ceilings before.
            guard distance > 0 else { return offset }

            let before = CombatRoot.length(Self.gap(from: center, to: zone))
            let allowed = min(Self.give, radius - before)
            let gained = distance - before
            if gained < allowed {
                let angle = CombatAngles.angle(ahead.x, ahead.y)
                push = [
                    ((allowed - gained) * CombatAngles.sine(angle)) >> 12,
                    ((allowed - gained) * CombatAngles.sine(angle + 1024)) >> 12,
                ]
            }
            step &+= push
        }

        return [step.x, offset.y, step.y]
    }

    /// Collision_TriggerOffsetGet. How far a point is outside the rectangle, zero on an axis where it is inside.
    private static func gap(from point: SIMD2<Int>, to zone: AirFrames.Ceiling) -> SIMD2<Int> {
        func outside(_ value: Int, _ range: ClosedRange<Int>) -> Int {
            value < range.lowerBound ? value - range.lowerBound : max(0, value - range.upperBound)
        }

        return [outside(point.x, zone.x), outside(point.y, zone.z)]
    }
}
