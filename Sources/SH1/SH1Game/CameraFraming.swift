import SHCore
import SH1Assets
import Foundation
import simd

/// PAL uses 255 progressive lines with a 240-unit projection distance.
/// The framing guard uses half the angle to a full screen, unlike the lens.
enum PALCamera {
    static let projection: Float = 240
    static let height: Float = 255

    static func fov(projection: Float = projection) -> Float {
        2 * atan(0.5 * height / projection) * 180 / .pi
    }
}

/// Screen_CutsceneCameraStateUpdate drives the automatic camera from
/// the border fade. OPEN.DMS has its own projection and bypasses this lens.
struct EventLens: Sendable {
    private(set) var shade: Double = 0
    private(set) var bottomOffset: Float = 0
    /// Whether the black bars are there to stay. False as soon as they begin to fade out.
    private(set) var isFramed = false

    // CutsceneActive suppresses the event zoom during OPEN's border exit.
    private var openingShade: Int?
    mutating func returnFromOpening() {
        openingShade = 4095
        shade = 1
        bottomOffset = 0.5
    }

    // 240 + ((377 - 240) * 4095 >> 12) = 376 at full shade.
    // Interpolate between endpoints to avoid stepping the zoom at 120 Hz.
    private static let closeProjection: Float = 376
    private func blendedProjection(from base: Float) -> Float {
        openingShade != nil ? base : base + Float(shade) * (Self.closeProjection - base)
    }
    var projection: Float { blendedProjection(from: PALCamera.projection) }
    var guardAngles: SIMD2<Float> {
        SIMD2(atan2(320, projection), atan2(PALCamera.height, projection)) / 2
    }

    mutating func advance(active: Bool, seconds: Double, effective: Int? = nil) {
        isFramed = active
        // vcSetEvCamRate receives the shade before this tick's update.
        bottomOffset = Float(shade) * 0.5
        if let openingShade, !active {
            let next = max(0, openingShade - (effective ?? Int(seconds * 4096)))
            self.openingShade = next == 0 ? nil : next
            shade = Double(next) / 4095
            return
        }
        openingShade = nil
        let next = shade + (active ? seconds : -seconds)
        // Avoid keeping a nearly invisible overlay alive for an extra frame.
        if next < 1e-10 { shade = 0 } else if next > 1 - 1e-10 { shade = 1 } else { shade = next }
    }

    func fov(gameplay: Float) -> Float {
        guard openingShade == nil, shade > 0 else { return gameplay }
        if shade == 1 { return PALCamera.fov(projection: Self.closeProjection) }
        let base = PALCamera.height * 0.5 / tan(gameplay * .pi / 360)
        return PALCamera.fov(projection: blendedProjection(from: base))
    }
}

struct CameraFraming: Sendable {
    private var angles = SIMD2<Float>.zero
    private var pan = CameraAxis()
    private var tilt = CameraAxis()
    private var baseYaw: Float = 0

    mutating func frame(
        _ subject: CameraSubject, from motion: CameraMotion, zone: CameraZone,
        lens: EventLens, farView: Bool, cut: Bool, seconds dt: Float
    ) -> CameraPose {
        let eye = SIMD3(motion.eye.x, motion.height, motion.eye.y)
        let feet = SIMD3(subject.center.x, subject.floor, subject.center.y) - eye
        let head = feet + [0, 1.7, 0]
        let lowerBound = feet + [0, lens.bottomOffset, 0]
        let aim: SIMD2<Float>
        switch zone.view {
        case .fixed(let yaw, let pitch):
            aim = [yaw, pitch]
        case .chase, .settle:
            let view = watch(subject, from: motion, zone: zone, lens: lens, farView: farView)
            let base = basis(for: zone.view, direction: view, moving: subject.speed > 0, cut: cut, dt: dt)
            var local = direction(base.inverse.act(view))
            if !farView {
                // In the local shot frame, move just enough to keep Harry
                // inside the guard angles. The head takes priority if cropped.
                let bottom = direction(base.inverse.act(lowerBound))
                let top = direction(base.inverse.act(head))
                let guardBand = lens.guardAngles
                let offset = (local.x - top.x).wrapped
                local.x += offset.clamped(-guardBand.x...guardBand.x) - offset
                let pitch = min(top.y + guardBand.y, max(bottom.y - guardBand.y, local.y))
                local.y += (pitch - local.y).clamped(-Float.pi / 6...Float.pi / 6)
            }
            aim = direction(base.act(ray(local)))
        }
        let turn = 2 * Float.pi
        if cut {
            angles = aim
            pan = CameraAxis()
            tilt = CameraAxis()
        } else {
            // The game expresses angular speeds in turns per second.
            let accel = 2.2 + min(2, subject.speed)
            angles.x += pan.advance(
                error: (aim.x - angles.x).wrapped, acceleration: accel * turn,
                maximum: 0.7 * turn, braking: accel * 3, seconds: dt)
            angles.y += tilt.advance(
                error: (aim.y - angles.y).wrapped, acceleration: 1.2 * turn,
                maximum: 0.22 * turn, braking: 9.6, seconds: dt)
        }
        return CameraPose(position: eye, yaw: angles.x, pitch: angles.y)
    }

    private func watch(
        _ subject: CameraSubject, from motion: CameraMotion,
        zone: CameraZone, lens: EventLens, farView: Bool
    ) -> SIMD3<Float> {
        let delta = subject.center - motion.eye
        let distance = simd_length(delta)
        var horizontal: SIMD2<Float>
        var down: Float
        if farView, let enemy = subject.enemy {
            let target = enemy.farWatch(from: subject, size: zone.size)
            horizontal = SIMD2(target.x, target.z) - motion.eye
            down = motion.height - target.y
        } else if farView {
            let reach: Float = zone.size == .tiny ? 2.8 : (zone.size == .small ? 5.5 : 10)
            horizontal = delta + subject.facing * reach
            down = motion.height - subject.floor - 0.8
        } else {
            let compact = zone.size == .tiny || zone.size == .small
            horizontal = delta + subject.facing * (compact ? 1 : 2.5)
            if case .chase = zone.view {
                let lead = max(0, (compact ? 4 : 8) - distance)
                horizontal += (distance > 0 ? delta / distance : [0, -1]) * lead
            }
            down = motion.height - subject.floor - lens.bottomOffset - zone.watchHeight
        }
        if case .chase = zone.view, zone.limitSky {
            let horizon = atan2(floor(PALCamera.height / 2), lens.projection)
            let minimumPitch = horizon - atan2(5 - motion.height, 13)
            down = max(down, simd_length(horizontal) * tan(minimumPitch))
        }
        return [horizontal.x, -down, horizontal.y]
    }

    /// Settle shots constrain the base to an authored yaw sector and slow
    /// the reorientation as the view approaches vertical.
    private mutating func basis(
        for view: CameraZone.View, direction vector: SIMD3<Float>,
        moving: Bool, cut: Bool, dt: Float
    ) -> simd_quatf {
        guard case .settle(let from, let to) = view else {
            baseYaw = 0
            return simd_quatf(real: 1, imag: .zero)
        }
        let a = direction(vector)
        let left = (a.x - from).wrapped, right = (a.x - to).wrapped
        let desired = left >= 0 && right <= 0 ? a.x : (abs(left) < abs(right) ? from : to)
        if cut {
            baseYaw = desired
        } else if moving && abs(a.y) < 75 * .pi / 180 {
            let step = (2 * Float.pi / 3) * dt
            baseYaw += (desired - baseYaw).wrapped.clamped(-step...step)
        }
        let curve: [Float] = [0, 15, 60, 110, 110]
        let t = min(4, abs(a.y) * 8 / .pi)
        let i = min(3, Int(t))
        let degrees = curve[i] + (curve[i + 1] - curve[i]) * (t - Float(i))
        let pitch = copysign(min(90, degrees) * .pi / 180, a.y)
        return simd_quatf(angle: -baseYaw, axis: [0, 1, 0]) * simd_quatf(angle: -pitch, axis: [1, 0, 0])
    }

    private func direction(_ v: SIMD3<Float>) -> SIMD2<Float> {
        [SIMD2(v.x, v.z).yaw, atan2(-v.y, hypot(v.x, v.z))]
    }

    private func ray(_ angles: SIMD2<Float>) -> SIMD3<Float> {
        let xz = SIMD2<Float>.forward(angles.x) * cos(angles.y)
        return [xz.x, -sin(angles.y), xz.y]
    }
}
