import SHCore
import SH1Assets
import Foundation
import simd

/// Inputs to the camera for one simulation step. The movement direction can
/// differ from the facing direction when sidestepping or backing up.
struct CameraSubject: Sendable {
    let center: SIMD2<Float>
    let floor, yaw, speed, turnRate: Float
    let facing, travel: SIMD2<Float>
    var enemy: CameraEnemy?

    init(_ player: TownPlayer, turnRate: Float = 0) {
        self.init(
            position: player.position, yaw: player.yaw, speed: player.speed,
            turnRate: turnRate, heading: player.travelHeading)
    }

    init(position: SIMD3<Float>, yaw: Float, speed: Float, turnRate: Float, heading: Float) {
        center = [position.x, position.z]
        floor = position.y
        self.yaw = yaw
        self.speed = speed
        self.turnRate = turnRate
        facing = .forward(yaw)
        travel = .forward(heading)
    }

    private init(_ subject: Self, yaw: Float, turnRate: Float) {
        center = subject.center
        floor = subject.floor
        self.yaw = yaw
        speed = subject.speed
        self.turnRate = turnRate
        facing = .forward(yaw)
        travel = subject.travel
        enemy = subject.enemy
    }

    /// The same step for a camera that has not caught up with Harry's turn. Roads still follow his travel.
    func seen(facing yaw: Float, turnRate: Float) -> Self {
        Self(self, yaw: yaw, turnRate: turnRate)
    }
}

extension SIMD2 where Scalar == Float {
    static func forward(_ yaw: Float) -> Self { [sin(yaw), -cos(yaw)] }
    var yaw: Float { self == .zero ? 0 : atan2(x, -y) }

    func limited(to limit: Float) -> Self {
        let length = simd_length(self)
        return length > limit ? self * (limit / length) : self
    }
}

extension Float {
    var wrapped: Float { atan2(sin(self), cos(self)) }
    func clamped(_ range: ClosedRange<Float>) -> Float {
        min(range.upperBound, max(range.lowerBound, self))
    }
}

/// MAP0 follow camera. A road guides the target, the eye follows the target,
/// and framing uses the actual eye. Only a cut snaps all three at once.
struct RoadCamera: Sendable {
    private var roads: CameraRoads
    private var heading: Float?
    private var exclusion: Float = 0
    private var motion = CameraMotion()
    private var framing = CameraFraming()
    private(set) var target = SIMD2<Float>.zero
    /// Whether the last update looked ahead. Fixed shots ignore the request.
    private(set) var isLookingAhead = false
    private(set) var pose = CameraPose(position: .zero, yaw: 0, pitch: 0)
    var zoneID: Int? { roads.current?.id }
    var view: CameraZone.View? { roads.current?.view }

    init(zones: [CameraZone]) {
        roads = CameraRoads(zones)
    }

    @discardableResult
    mutating func update(
        _ subject: CameraSubject, seconds dt: Float, farView: Bool = false,
        lens: EventLens = EventLens()
    ) -> Bool {
        // vcSetCameraUseWarp supplies the initial distance for fixed shots.
        if roads.current == nil {
            motion.move(
                to: subject.center - subject.facing * 1.5, height: subject.floor + 1.7,
                cut: true, seconds: 0)
        }
        let cut = roads.select(at: subject.center, travel: subject.travel, hasEnemy: subject.enemy != nil)
        guard let zone = roads.current else { return false }
        // vcRetFarWatchRate and vcSetFlagsByCamMvType. Looking
        // ahead warps the target, while the actual eye keeps moving.
        let watch: Bool
        switch zone.view {
        case .chase, .settle: watch = farView && lens.bottomOffset == 0
        case .fixed: watch = false
        }
        isLookingAhead = watch
        let ideal = idealPosition(for: subject, zone: zone)
        if cut || watch {
            exclusion = 0
            target = ideal
        }
        let distance = simd_distance(target, subject.center)
        let speed = subject.speed + 1 + abs(subject.turnRate) * 8 / (2 * .pi)
        let step = speed.clamped(2.2...6) * dt
        var next = target + (ideal - target).limited(to: step)
        if case .chase = zone.view, zone.excludeFront {
            next = avoidPlayer(next, subject: subject, zone: zone, seconds: dt)
        }
        // The original height rule uses the previous target's separation.
        let height = zone.cameraHeight(floor: subject.floor, distance: distance)
        target += (next - target).limited(to: step)
        motion.move(to: target, height: height, cut: cut, seconds: dt)
        pose = framing.frame(subject, from: motion, zone: zone, lens: lens, farView: watch, cut: cut, seconds: dt)
        return cut
    }

    private mutating func idealPosition(for subject: CameraSubject, zone: CameraZone) -> SIMD2<Float> {
        let center = subject.center
        if case .fixed(let yaw, _) = zone.view {
            let outside = simd_max(zone.rail.low - center, center - zone.rail.high)
            let retreat = 1.5 + max(0, outside.max()) / 2
            let distance = simd_distance(center, motion.eye)
            let lead = 0.7 * ((7 - distance) / 5.5).clamped(0...1)
            return zone.rail.constrain(center + subject.facing * lead - .forward(yaw) * retreat)
        }

        // Retain which side of the player the ideal camera was on. While
        // turning the previous heading can stay anywhere inside the arc.
        let behind = subject.yaw - .pi
        let delta = ((heading ?? behind) - behind).wrapped
        let arc = Float.pi / 15
        let turning = abs(subject.turnRate) > .pi / 9
        let side = turning ? delta.clamped(-arc...arc) : (delta >= 0 ? arc : -arc)
        heading = behind + side
        let gap = simd_distance(center, zone.rail.constrain(center))
        let rise = max(0, abs(motion.height - subject.floor) - 1.5)
        let distance = zone.followDistance(at: hypot(gap, rise))
        return zone.rail.constrain(center + .forward(behind + side) * distance)
    }

    /// Interpolated every 22.5 degrees from directly in front to directly behind.
    private static let radii: [Float] = [4, 4, 3.7, 3.2, 2.7, 2.3, 1.9, 1.5, 1.3]

    private mutating func avoidPlayer(
        _ point: SIMD2<Float>, subject: CameraSubject,
        zone: CameraZone, seconds dt: Float
    ) -> SIMD2<Float> {
        let v = point - subject.center
        let index = abs((v.yaw - subject.yaw).wrapped) * 8 / .pi
        let i = min(Int(index), 7)
        let radius = Self.radii[i] + (Self.radii[i + 1] - Self.radii[i]) * (index - Float(i))
        let scale: Float = zone.size == .tiny || zone.size == .outdoor ? 0.7 : 1
        exclusion = max(radius * scale, exclusion - dt * 0.5)
        guard simd_length(v) < exclusion else { return point }
        let rail = roads.rail(for: point, player: subject.center, zone: zone)
        return rail.constrain(subject.center + .forward(v.yaw) * exclusion)
    }
}

private extension CameraZone {
    func followDistance(at gap: Float) -> Float {
        let radius: Float
        let blend: ClosedRange<Float>
        switch size {
        case .tiny: (radius, blend) = (1.8, 0.7...2)
        case .small: (radius, blend) = (2, 0.7...3)
        case .wide, .outdoor: (radius, blend) = (2.5, 2...5)
        }
        // The game's mixed Q8/Q12 expression blends towards 6.4 / 16 m.
        let t = (gap.clamped(blend) - blend.lowerBound) / (blend.upperBound - blend.lowerBound)
        return radius + (0.4 - radius) * t
    }

    func cameraHeight(floor: Float, distance: Float) -> Float {
        let ideal: Float
        if case .fixed = view { ideal = floor } else { ideal = (floor + 2.1).clamped(heights) }
        let near = ((7 - distance.clamped(1.2...7)) * 0.1724).clamped(0...1)
        switch elevation {
        case .chase:
            let range = max(0, distance - 0.3) / 4
            let center = floor + 1.95
            return ideal.clamped((center - range)...(center + range))
        case .settle: return heights.lowerBound + (heights.upperBound - heights.lowerBound) * near
        case .distance: return heights.upperBound + (heights.lowerBound - heights.upperBound) * near
        case .bounded: return ideal.clamped(heights)
        }
    }
}
