import Foundation
import SHCore
import SH1Assets
import simd

/// vcRenewalCamMatAng. The view is a turn away from a base, and only that turn has inertia.
///
/// The base looks straight ahead on most roads. A settle road keeps it within two angles of its own, so a view
/// outside of them leans. In the alley the picture ends up on its side, or upside down.
struct CameraFraming: Sendable {
    /// Metres above the floor for the top of Harry's head.
    private static let headHeight: Float = 1.7
    private static let turn = 2 * Float.pi
    /// Radians per second for the base of a settle road, and the pitch from which it stands still.
    private static let baseRate = turn / 3, baseLimit = turn * 75 / 360
    /// The pitch of that base at every 22.5 degrees of the view, up to the vertical.
    private static let basePitches: [Float] = [0, 15, 60, 110, 110].map { $0 * .pi / 180 }
    /// Harry's speed quickens the turn to the side, up to this one.
    private static let mostHaste: Float = 2
    /// The most that keeping Harry in the picture tilts the view.
    private static let guardLimit = turn / 12

    private var base = ViewAngles.zero
    private var offset = ViewAngles.zero
    /// How far a view through Harry's eyes leans.
    private var headRoll: Float = 0
    private var pan = CameraAxis(), tilt = CameraAxis(), lean = CameraAxis()

    /// - Parameters:
    ///   - view: How to look, which differs from the zone's own way in a doorway.
    ///   - farShare: From 0 for a view of Harry to 1 for a view of what is ahead of him.
    ///   - headShare: How much Harry's head turns the view, from 0 to 1.
    ///   - keepsInPicture: Whether Harry may not leave the picture.
    mutating func frame(
        _ subject: CameraSubject, from motion: CameraMotion, zone: CameraZone, view: CameraZone.View,
        lens: EventLens, farShare: Float, headShare: Float = 0, keepsInPicture: Bool, cut: Bool, seconds dt: Float
    ) -> CameraPose {
        let eye = motion.position
        var aim: ViewAngles
        if case .fixed(let yaw, let pitch) = view {
            rebase(to: .zero)
            aim = ViewAngles(yaw: yaw, pitch: pitch)
        } else {
            let watched = watch(
                subject, from: motion, zone: zone, view: view, lens: lens, farShare: farShare, headShare: headShare)
            rebase(to: nextBase(for: view, toward: watched, moving: subject.speed > 0, cut: cut, seconds: dt))
            let inverse = base.rotation.inverse
            aim = ViewAngles(toward: inverse.act(watched))
            aim.roll = headRoll
            if keepsInPicture {
                let feet = SIMD3(subject.center.x, subject.floor, subject.center.y) - eye
                aim = keepInPicture(
                    aim, head: ViewAngles(toward: inverse.act(feet + [0, Self.headHeight, 0])),
                    bottom: ViewAngles(toward: inverse.act(feet + [0, lens.bottomOffset, 0])),
                    within: lens.guardAngles)
            }
        }

        // vcGetUseWatchAndCamMvParam
        var limits = CameraLimits()
        limits.turn.quicken(by: headShare)
        limits.turn.pan.acceleration += min(Self.mostHaste, subject.speed)
        return turn(to: aim, eye: eye, cut: cut, limits: limits, seconds: dt)
    }

    /// Looks at a point that a script has chosen. Harry may leave the picture, and his speed does not matter.
    mutating func frame(
        _ point: SIMD3<Float>, from motion: CameraMotion, limits: CameraLimits, cut: Bool, seconds dt: Float
    ) -> CameraPose {
        let eye = motion.position
        rebase(to: .zero)
        return turn(to: ViewAngles(toward: point - eye), eye: eye, cut: cut, limits: limits, seconds: dt)
    }

    private mutating func turn(
        to aim: ViewAngles, eye: SIMD3<Float>, cut: Bool, limits: CameraLimits, seconds dt: Float
    ) -> CameraPose {
        if cut {
            offset = aim
            pan = CameraAxis()
            tilt = CameraAxis()
            lean = CameraAxis()
        } else {
            turnOffset(to: aim, limits: limits, seconds: dt)
        }
        return CameraPose(position: eye, angles: ViewAngles(rotation: base.rotation * offset.rotation))
    }

    /// vcAdjCamOfsAngByOfsAngSpd. The game expresses angular speeds in turns per second.
    private mutating func turnOffset(to aim: ViewAngles, limits: CameraLimits, seconds dt: Float) {
        offset.yaw += pan.advance(
            error: (aim.yaw - offset.yaw).wrapped, acceleration: limits.turn.pan.acceleration * Self.turn,
            maximum: limits.turn.pan.speed * Self.turn, braking: limits.turn.pan.acceleration * 3, seconds: dt)
        offset.pitch += tilt.advance(
            error: (aim.pitch - offset.pitch).wrapped, acceleration: limits.turn.tilt.acceleration * Self.turn,
            maximum: limits.turn.tilt.speed * Self.turn, braking: limits.turn.tilt.acceleration * 8, seconds: dt)
        offset.roll += lean.advance(
            error: (aim.roll - offset.roll).wrapped, acceleration: 0.4 * Self.turn,
            maximum: 0.4 * Self.turn, braking: 3, seconds: dt)
    }

    /// vcRenewalBaseCamAngAndAdjustOfsCamAng. The picture stays the same, seen from another base.
    private mutating func rebase(to next: ViewAngles) {
        guard next != base else { return }

        offset = ViewAngles(rotation: next.rotation.inverse * base.rotation * offset.rotation)
        base = next
    }

    /// vcMakeNewBaseCamAng.
    private func nextBase(
        for view: CameraZone.View, toward vector: SIMD3<Float>, moving: Bool, cut: Bool, seconds dt: Float
    ) -> ViewAngles {
        guard case .settle(let from, let to) = view else { return .zero }

        let direction = ViewAngles(toward: vector)
        let left = (direction.yaw - from).wrapped, right = (direction.yaw - to).wrapped
        var yaw = left >= 0 && right <= 0 ? direction.yaw : (abs(left) < abs(right) ? from : to)
        if !cut {
            let step = moving && abs(direction.pitch) < Self.baseLimit ? Self.baseRate * dt : 0
            yaw = base.yaw + (yaw - base.yaw).wrapped.clamped(-step...step)
        }

        let position = min(4, abs(direction.pitch) * 8 / .pi), index = min(3, Int(position))
        let low = Self.basePitches[index], high = Self.basePitches[index + 1]
        let pitch = min(.pi / 2, low + (high - low) * (position - Float(index)))
        return ViewAngles(yaw: yaw, pitch: copysign(pitch, direction.pitch))
    }

    /// vcAdjCamOfsAngByCharaInScreen. The head takes priority if both ends of Harry do not fit.
    private func keepInPicture(
        _ aim: ViewAngles, head: ViewAngles, bottom: ViewAngles, within half: SIMD2<Float>
    ) -> ViewAngles {
        let side = (head.yaw - aim.yaw).wrapped
        let above = (aim.pitch - head.pitch).wrapped, below = (aim.pitch - bottom.pitch).wrapped
        var rise = min(0, below + half.y)
        if above - rise > half.y { rise = above - half.y }

        var result = aim
        result.yaw += side - side.clamped(-half.x...half.x)
        result.pitch -= rise.clamped(-Self.guardLimit...Self.guardLimit)
        return result
    }

    /// vcAutoRenewalWatchTgtPosAndAngZ, from the eye.
    private mutating func watch(
        _ subject: CameraSubject, from motion: CameraMotion, zone: CameraZone, view: CameraZone.View,
        lens: EventLens, farShare: Float, headShare: Float
    ) -> SIMD3<Float> {
        let near = nearWatch(subject, from: motion, zone: zone, view: view, lens: lens)
        var result = near, isSelfView = false
        if farShare > 0 { result += (farWatch(subject, from: motion, zone: zone) - near) * farShare }
        if case .shoulder = view { isSelfView = true } else { headRoll = 0 }
        if headShare > 0, let head = subject.head {
            SelfView.turn(&result, roll: &headRoll, with: head, of: subject, share: headShare)
        }

        var limitsSky = zone.limitSky && isSelfView
        if case .chase = zone.view { limitsSky = zone.limitSky }
        if limitsSky {
            // vcAdjustWatchYLimitHighWhenFarView.
            let horizon = atan2(floor(PALCamera.height / 2), lens.projection)
            let minimumPitch = horizon - atan2(5 - motion.height, 13)
            result.y = min(result.y, -hypot(result.x, result.z) * tan(minimumPitch))
        }
        return result
    }

    /// vcMakeNormalWatchTgtPos.
    private func nearWatch(
        _ subject: CameraSubject, from motion: CameraMotion, zone: CameraZone, view: CameraZone.View, lens: EventLens
    ) -> SIMD3<Float> {
        let delta = subject.center - motion.eye
        let distance = simd_length(delta)
        let compact = zone.size == .tiny || zone.size == .small
        var point = delta + subject.facing * (compact ? 1 : 2.5)
        if case .chase = view {
            let lead = max(0, (compact ? 4 : 8) - distance)
            point += (distance > 0 ? delta / distance : [0, -1]) * lead
        }
        return [point.x, subject.floor + lens.bottomOffset + zone.watchHeight - motion.height, point.y]
    }

    /// vcMakeFarWatchTgtPos.
    private func farWatch(_ subject: CameraSubject, from motion: CameraMotion, zone: CameraZone) -> SIMD3<Float> {
        let eye = motion.position
        if let enemy = subject.enemy { return enemy.farWatch(from: subject, size: zone.size) - eye }

        let reach: Float = zone.size == .tiny ? 2.8 : (zone.size == .small ? 5.5 : 10)
        let point = subject.center + subject.facing * reach
        return SIMD3(point.x, subject.floor + 0.8, point.y) - eye
    }
}
