import Foundation
import SH1Assets
import simd

extension CameraZone.Region {
    /// How far a point is beyond the bounds of each axis, negative inside. A region with its bounds the wrong way
    /// round answers for the first one that the game checks.
    func clearance(of p: SIMD2<Float>) -> SIMD2<Float> {
        let below = low - p, above = p - high
        return [above.x > 0 ? above.x : max(below.x, above.x), below.y > 0 ? below.y : max(below.y, above.y)]
    }

    /// vcGetXZSumDistFromLimArea. Outside a rectangle the game adds both clearances. Inside a merged
    /// street, negative distance makes the deeper of two crossings win.
    func distance(to p: SIMD2<Float>, signed: Bool) -> Float {
        let d = clearance(of: p)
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

/// The choice between the roads of a map around Harry. Records are in disc order.
struct CameraRoads: Sendable {
    /// Extra metres that a nearer road needs to take over from the current one.
    private static let margin: Float = 0.35, eventMargin: Float = 0.15
    /// Harry stays on a road while he walks along it, to within 20 degrees.
    private static let along = cos(Float.pi / 9)

    private let zones: [CameraZone]
    private var hasEnemy = false
    /// Whether one of the roads looks through Harry's eyes.
    let hasSelfView: Bool
    /// The road for wherever Harry is. Nil until the first choice.
    private(set) var current: CameraZone?

    init(_ zones: [CameraZone]) {
        self.zones = zones
        hasSelfView = zones.contains { if case .shoulder = $0.view { true } else { false } }
    }

    /// vcSetCurNearRoadInVC_WORK. A cut resets position and angular velocities together.
    mutating func select(at p: SIMD2<Float>, travel: SIMD2<Float>, hasEnemy: Bool = false) -> Bool {
        self.hasEnemy = hasEnemy
        let (next, distance) = nearest(to: p)
        guard next.id != current?.id else { return false }
        if let current, !current.isOpen, nearby(current, at: p),
            keeps(current, over: next, at: distance, from: p, travel: travel)
        {
            return false
        }

        let previous = current
        current = next
        return previous == nil || previous?.cutOnExit == true || next.cutOnEntry
    }

    /// vcGetBestNewCurNearRoad. Each kind offers its nearest road, the last one of a tie, and then the kinds compete:
    /// one with a higher priority wins from within its trigger, else the nearer one does.
    private func nearest(to p: SIMD2<Float>) -> (zone: CameraZone, distance: Float) {
        var best: (zone: CameraZone, distance: Float)?
        for kind in [CameraZone.Priority.event, .road, .effect] {
            var offer: (zone: CameraZone, distance: Float)?
            for zone in zones where zone.priority == kind && nearby(zone, at: p) {
                let distance = zone.trigger.distance(to: p, signed: zone.merge)
                if distance <= offer?.distance ?? .infinity { offer = (zone, distance) }
            }

            guard let offer else { continue }
            guard let leader = best else {
                best = offer
                continue
            }

            let wins =
                offer.zone.priority.rawValue > leader.zone.priority.rawValue
                ? offer.distance <= 0 || offer.distance < leader.distance
                : leader.distance > 0 && offer.distance < leader.distance
            if wins { best = offer }
        }
        return best ?? (.open, CameraZone.open.trigger.distance(to: p, signed: false))
    }

    /// Filter before both the priority pass and the old road's hysteresis test. A disabled road cannot retain its shot.
    private func nearby(_ zone: CameraZone, at p: SIMD2<Float>) -> Bool {
        if hasEnemy ? zone.excludesEnemy : zone.requiresEnemy { return false }
        return zone.trigger.containsNearby(p) || zone.rail.containsNearby(p)
    }

    private func keeps(
        _ road: CameraZone, over next: CameraZone, at nextDistance: Float, from p: SIMD2<Float>, travel: SIMD2<Float>
    ) -> Bool {
        let margin = road.priority == .event ? Self.eventMargin : Self.margin
        let distance = road.trigger.distance(to: p, signed: road.merge)
        if next.priority.rawValue < road.priority.rawValue && distance < 2 * margin { return true }
        if next.priority.rawValue > road.priority.rawValue && nextDistance <= 0 { return false }

        let span = road.rail.high - road.rail.low
        let forward = span.x > span.y ? travel.x : travel.y
        return nextDistance >= distance - margin || (distance < 0 && abs(forward) > Self.along)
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
