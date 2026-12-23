import Foundation
import SH1Assets
import simd

extension CameraZone.Region {
    /// Outside a rectangle the game adds both clearances. Inside a merged
    /// street, negative distance makes the deeper of two crossings win.
    func distance(to p: SIMD2<Float>, signed: Bool) -> Float {
        let d = simd_max(low - p, p - high)
        if signed && d.max() < 0 { return d.max() }
        return max(0, d.x) + max(0, d.y)
    }

    func containsNearby(_ p: SIMD2<Float>) -> Bool {
        simd_max(low - p, p - high).max() <= 20
    }

    /// The one-metre inset collapses a narrow rail to its centre line.
    func constrain(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let mid = (low + high) / 2
        return simd_clamp(p, simd_min(low + 1, mid), simd_max(high - 1, mid))
    }
}

/// MAP0 road choice and hysteresis. Records are in disc order, including
/// the tie break in favour of the last matching region of equal priority.
struct CameraRoads: Sendable {
    private let zones: [CameraZone]
    private var hasEnemy = false
    private(set) var current: CameraZone?

    init(_ zones: [CameraZone]) {
        self.zones = zones
    }

    private func nearby(_ zone: CameraZone, at p: SIMD2<Float>) -> Bool {
        // Filter before both the priority pass and the old road's
        // hysteresis test. A disabled road cannot retain its shot.
        if hasEnemy ? zone.excludesEnemy : zone.requiresEnemy { return false }
        return zone.trigger.containsNearby(p) || zone.rail.containsNearby(p)
    }

    /// A cut resets position and angular velocities together.
    mutating func select(at p: SIMD2<Float>, travel: SIMD2<Float>, hasEnemy: Bool = false) -> Bool {
        self.hasEnemy = hasEnemy
        var best: CameraZone?
        var bestDistance = Float.infinity
        for zone in zones where nearby(zone, at: p) {
            let d = zone.trigger.distance(to: p, signed: zone.merge)
            if let best {
                if zone.priority == best.priority {
                    guard d <= bestDistance else { continue }
                } else if zone.priority.rawValue > best.priority.rawValue {
                    guard d <= 0 || d < bestDistance else { continue }
                } else if bestDistance <= 0 || d >= bestDistance {
                    continue
                }
            }
            best = zone
            bestDistance = d
        }
        guard let next = best, next.id != current?.id else { return false }
        let previous = current
        if let old = previous, nearby(old, at: p) {
            let margin: Float = old.priority == .event ? 0.15 : 0.35
            let distance = old.trigger.distance(to: p, signed: old.merge)
            if next.priority.rawValue < old.priority.rawValue && distance < 2 * margin { return false }
            let entered = next.priority.rawValue > old.priority.rawValue && bestDistance <= 0
            if !entered {
                let span = old.rail.high - old.rail.low
                let along = span.x > span.y ? travel.x : travel.y
                if bestDistance >= distance - margin || (distance < 0 && abs(along) > cos(Float.pi / 9)) {
                    return false
                }
            }
        }
        current = next
        return previous == nil || previous?.cutOnExit == true || next.cutOnEntry
    }

    /// At intersections the camera may travel on the crossing street
    /// before Harry has switched roads.
    func rail(for point: SIMD2<Float>, player: SIMD2<Float>, zone: CameraZone) -> CameraZone.Region {
        guard zone.merge else { return zone.rail }
        var result = zone.rail
        var distance = Float.zero
        for candidate in zones
        where candidate.merge && candidate.priority == zone.priority
            && nearby(candidate, at: player)
        {
            let d = candidate.rail.distance(to: point, signed: true)
            if d <= distance {
                result = candidate.rail
                distance = d
            }
        }
        return result
    }
}
