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
    /// Only for a camera that ``RoadCamera/followsHead(farView:mode:)``.
    var head: HeadView?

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
        head = subject.head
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
}

extension Comparable {
    func clamped(_ range: ClosedRange<Self>) -> Self { min(range.upperBound, max(range.lowerBound, self)) }
}

/// vcExecCamera, for any map. A road guides the target, the eye follows the target,
/// and framing uses the actual eye. Only a cut snaps all three at once.
struct RoadCamera: Sendable {
    private struct Shot: Sendable {
        let eye, target: SIMD3<Float>
        var limits = CameraLimits()
    }

    private var roads: CameraRoads
    /// The side of Harry that the ideal camera is on.
    private var heading: Float = 0
    private var exclusion: Float = 0
    private var motion = CameraMotion()
    private var framing = CameraFraming()
    private var door: CameraDoor?
    /// The doorway to begin in with the next update.
    private var entrance: CameraDoor.Sway?
    /// The shot of a script, which overrules the road.
    private var shot: Shot?
    /// What the next update shows at once of its shot. A road takes any cut for a whole one.
    private var cuts: CameraCut = []
    private(set) var target = SIMD2<Float>.zero
    /// Whether the last update looked ahead. Fixed shots ignore the request.
    private(set) var isLookingAhead = false
    /// Whether the last update looked through Harry's eyes.
    private(set) var isSelfView = false
    /// Whether the player held the view button at the last update.
    private var wantedFarView = false
    /// For the shaking of ``SelfView``, which goes on from where it has stopped.
    private var shakenTime = 0.0
    private(set) var pose = CameraPose(position: .zero, yaw: 0, pitch: 0)
    /// The place of the road in the table of the map, or nil away from all of them.
    var zoneID: Int? { roads.current.flatMap { $0.isOpen ? nil : $0.id } }
    var view: CameraZone.View? { roads.current?.view }
    /// Vc_LensFlareTypeGet
    var sun: CameraZone.Sun { roads.current?.sun ?? .none }
    /// Whether a script owns the camera.
    var isDirected: Bool { shot != nil }

    /// - Parameter entrance: Set after a door that has the camera follow Harry through it.
    init(zones: [CameraZone], entrance: CameraDoor.Sway? = nil) {
        roads = CameraRoads(zones)
        self.entrance = entrance
    }

    /// Takes effect with the next update.
    mutating func apply(_ command: CameraCommand) {
        switch command {
        case .shot(let eye, let target, let cuts):
            shot = Shot(eye: eye, target: target)
            self.cuts = cuts ? .all : []
        case .slowShot(let eye, let target, let cuts, let limits):
            shot = Shot(eye: eye, target: target, limits: limits)
            self.cuts = cuts
        case .release(let cuts):
            shot = nil
            if cuts { self.cuts = .all }
        }
    }

    /// Whether the next update needs ``CameraSubject/head``.
    func followsHead(farView: Bool, mode: FarView) -> Bool {
        farView && mode == .selfView || door != nil || entrance != nil || roads.hasSelfView
    }

    /// Returns whether the picture has cut.
    ///
    /// - Parameters:
    ///   - farView: Whether the player holds the view button.
    ///   - mode: What it does.
    @discardableResult
    mutating func update(
        _ subject: CameraSubject, seconds dt: Float, farView: Bool = false, mode: FarView = .ahead,
        lens: EventLens = EventLens()
    ) -> Bool {
        // vcSetCameraUseWarp supplies the initial distance for fixed shots.
        let isFirst = roads.current == nil
        if isFirst {
            heading = subject.yaw - .pi
            motion.move(
                to: subject.center - subject.facing * 1.5, height: subject.floor + 1.7,
                cut: true, seconds: 0)
        }
        updateDoor(for: subject, seconds: dt)
        let crosses = roads.select(at: subject.center, travel: subject.travel, hasEnemy: subject.enemy != nil)
        guard let zone = roads.current else { return false }

        let wasSelfView = isSelfView, isNewFarView = farView && !wantedFarView
        defer {
            cuts = []
            wantedFarView = farView
        }
        isSelfView = false
        if let shot {
            // A road that would cut passes unseen behind the shot.
            return show(shot, cuts: isFirst ? .all : cuts, seconds: dt)
        }

        let cut = crosses || !cuts.isEmpty
        let hasOptionalView = farView && mode == .selfView && lens.bottomOffset == 0
        if hasOptionalView || looksThroughHarry(zone) {
            let isNew = cut || hasOptionalView && isNewFarView
            showSelfView(of: subject, zone: zone, lens: lens, hasOption: mode != .ahead, isNew: isNew, seconds: dt)
            return cut || !wasSelfView
        }

        // Looking ahead warps the target, while the actual eye keeps moving.
        let share = farShare(for: subject, zone: zone, requested: farView && mode == .ahead, lens: lens)
        isLookingAhead = share > 0 && farView
        let ideal = door?.idealPosition(for: subject) ?? idealPosition(for: subject, zone: zone)
        if cut || share > 0 {
            exclusion = 0
            target = ideal
        }

        let head = subject.head ?? HeadView(above: subject)
        let headShare =
            door == nil
            ? 0 : SelfView.share(of: head, from: motion.position, enemy: subject.enemy, isDoor: true)
        let distance = simd_distance(target, subject.center)
        let speed = subject.speed + 1 + abs(subject.turnRate) * 8 / (2 * .pi)
        let step = speed.clamped(2.2...6) * dt
        var next = target + (ideal - target).limited(to: step)
        if door == nil, case .chase = zone.view, zone.excludeFront {
            next = avoidPlayer(next, subject: subject, zone: zone, seconds: dt)
        }

        // The original height rule uses the previous target's separation.
        let height = door?.eyeHeight ?? zone.cameraHeight(floor: subject.floor, distance: distance)
        target += (next - target).limited(to: step)
        motion.move(to: target, height: height, cut: cut, seconds: dt)
        pose = framing.frame(
            subject, from: motion, zone: zone, view: door == nil ? zone.view : .chase, lens: lens, farShare: share,
            headShare: headShare, keepsInPicture: share == 0 && door == nil, cut: cut, seconds: dt)
        return cut
    }

    private func looksThroughHarry(_ zone: CameraZone) -> Bool {
        if case .shoulder = zone.view, door == nil { true } else { false }
    }

    /// The eye goes with the head at once, and only the view has inertia.
    private mutating func showSelfView(
        of subject: CameraSubject, zone: CameraZone, lens: EventLens, hasOption: Bool, isNew: Bool, seconds dt: Float
    ) {
        let head = subject.head ?? HeadView(above: subject)
        let share = SelfView.share(of: head, from: motion.position, enemy: subject.enemy, isDoor: false)
        let eye = SelfView.eye(for: subject, head: head, isFirst: isNew, hasOption: hasOption)
        isSelfView = true
        isLookingAhead = false
        exclusion = 0
        target = [eye.x, eye.z]
        motion.move(to: target, height: eye.y, cut: true, seconds: dt)
        pose = framing.frame(
            subject, from: motion, zone: zone, view: .shoulder, lens: lens, farShare: 1, headShare: share,
            keepsInPicture: false, cut: isNew, seconds: dt)
        shakenTime += Double(dt)
        pose = CameraPose(position: pose.position, angles: SelfView.shaking(pose.angles, at: shakenTime))
    }

    /// Returns whether the picture has jumped. A script can cut to the same place again and again.
    private mutating func show(_ shot: Shot, cuts: CameraCut, seconds dt: Float) -> Bool {
        let old = pose
        isLookingAhead = false
        target = [shot.eye.x, shot.eye.z]
        motion.move(to: target, height: shot.eye.y, limits: shot.limits, cut: cuts.contains(.eye), seconds: dt)
        pose = framing.frame(
            shot.target, from: motion, limits: shot.limits, cut: cuts.contains(.view), seconds: dt)
        return cuts.contains(.eye) && pose.position != old.position || cuts.contains(.view) && pose.angles != old.angles
    }

    /// vcPreSetDataInVC_WORK and vcRetCurCamMvType.
    private mutating func updateDoor(for subject: CameraSubject, seconds dt: Float) {
        if let entrance {
            door = CameraDoor(subject, sway: entrance)
            self.entrance = nil
        }
        if door?.isOver(for: subject, seconds: dt) == true { door = nil }
    }

    /// vcRetFarWatchRate, from 0 to 1. Fixed shots ignore the request.
    private func farShare(
        for subject: CameraSubject, zone: CameraZone, requested: Bool, lens: EventLens
    ) -> Float {
        guard lens.bottomOffset == 0 else { return 0 }
        if let door { return requested ? 1 : door.farShare(for: subject) }
        if case .fixed = zone.view { return 0 }

        return requested ? 1 : 0
    }

    private mutating func idealPosition(for subject: CameraSubject, zone: CameraZone) -> SIMD2<Float> {
        let center = subject.center
        if case .fixed(let yaw, _) = zone.view {
            let retreat = 1.5 + max(0, zone.rail.clearance(of: center).max()) / 2
            let distance = simd_distance(center, motion.eye)
            let lead = 0.7 * ((7 - distance) / 5.5).clamped(0...1)
            return zone.rail.constrain(center + subject.facing * lead - .forward(yaw) * retreat)
        }

        // Retain which side of the player the ideal camera was on. While
        // turning the previous heading can stay anywhere inside the arc.
        let behind = subject.yaw - .pi
        let delta = (heading - behind).wrapped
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
        if case .fixed = view { ideal = floor } else { ideal = limited(floor + 2.1) }
        let near = ((7 - distance.clamped(1.2...7)) * 0.1724).clamped(0...1)
        switch elevation {
        case .chase:
            let range = max(0, distance - 0.3) / 4
            let center = floor + 1.95
            return ideal.clamped((center - range)...(center + range))
        case .settle: return lowest + (highest - lowest) * near
        case .distance: return highest + (lowest - highest) * near
        case .bounded: return limited(ideal)
        }
    }

    /// CLAMP looks at the upper limit first, which tells for limits the wrong way round.
    private func limited(_ height: Float) -> Float {
        height > highest ? highest : max(lowest, height)
    }
}
