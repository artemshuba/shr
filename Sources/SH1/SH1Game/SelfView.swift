import Foundation
import SHCore
import simd

/// VC_MV_SELF_VIEW. The camera stands at Harry's head and turns with it.
///
/// One road of the last maps has it, and the option of the finished game shows it for the view button. The camera of a
/// doorway follows the head a little too.
struct SelfView: Sendable {
    /// Where the eye stands from the head: how far around Harry, in radians, how far away and how much higher.
    private struct Stand {
        let turn: Float
        let distance: Float = 0.18
        let rise: Float
    }

    /// vcMakeIdealCamPosByHeadPos, for the road and with the option.
    private static let road = Stand(turn: .pi * 170 / 180, rise: -0.1)
    private static let option = Stand(turn: .pi * 140 / 180, rise: -0.07)
    /// The top of Harry, where the eye is in the first picture.
    private static let top: Float = 1.7

    /// vcRetSelfViewEffectRate. The most that the head turns the view in a doorway.
    private static let doorShare: Float = 0.35
    /// The head turns all of the view up to the first distance from the eye and nothing from the second one on.
    private static let near: Float = 0.5, far: Float = 1.2
    /// An enemy closer than the second distance draws the look to itself, and closer than the first one all of it.
    private static let closeEnemy: Float = 2, farEnemy: Float = 4

    private static let degree = Float.pi / 180
    /// How steep the view goes up or down before the head adds its part.
    private static let steepest = 70 * degree

    /// How much the head turns the view, from 0 to 1.
    static func share(of head: HeadView, from eye: SIMD3<Float>, enemy: CameraEnemy?, isDoor: Bool) -> Float {
        let closeness = ((far - simd_distance(eye, head.position)) / (far - near)).clamped(0...1)
        let calm =
            enemy.map { ((Float($0.distance) / 4096 - closeEnemy) / (farEnemy - closeEnemy)).clamped(0...1) } ?? 1
        return (isDoor ? doorShare : 1) * closeness * calm
    }

    /// - Parameters:
    ///   - isFirst: Whether the view is new. It begins above the middle of Harry.
    ///   - hasOption: Whether the player has chosen this view.
    static func eye(for subject: CameraSubject, head: HeadView, isFirst: Bool, hasOption: Bool) -> SIMD3<Float> {
        guard !isFirst else { return [subject.center.x, subject.floor + top, subject.center.y] }

        let stand = hasOption ? option : road, way = SIMD2<Float>.forward(subject.yaw + stand.turn) * stand.distance
        return head.position + [way.x, stand.rise, way.y]
    }

    /// vcMixSelfViewEffectToWatchTgtPos
    ///
    /// - Parameters:
    ///   - way: From the eye to what it looks at.
    ///   - roll: How far the view leans, which goes on from the picture before.
    static func turn(
        _ way: inout SIMD3<Float>, roll: inout Float, with head: HeadView, of subject: CameraSubject, share: Float
    ) {
        let look = look(of: head, harry: subject.yaw, over: ViewAngles(toward: way), hasEnemy: subject.enemy != nil)
        roll += (look.roll - roll).wrapped * share
        let ahead = ViewAngles(yaw: look.yaw, pitch: look.pitch).rotation.act([0, 0, -1])
        way += (ahead * simd_length(way) - way) * share
    }

    /// Where the head looks, with the pitch of the view that it changes.
    private static func look(of head: HeadView, harry yaw: Float, over view: ViewAngles, hasEnemy: Bool) -> ViewAngles {
        let turn = (head.angles.yaw - yaw).wrapped, base = view.pitch.clamped(-steepest...steepest)
        var look = ViewAngles(yaw: yaw, pitch: 0.7 * base, roll: head.angles.roll / 2)
        guard !head.falls else {
            look.yaw = head.angles.yaw
            return look
        }

        let nod = head.angles.pitch + base / 2
        switch head.motion {
        case .idle:
            // The first degrees count in full.
            let free = 4 * degree, rest = max(0, abs(turn) - free)
            look.yaw += copysign(min(abs(turn), free) + rest / 8, turn)
            look.pitch = nod + 8 * degree
        case .walk, .run:
            look.yaw += (turn / 8).clamped(-10 * degree...10 * degree)
            look.pitch = nod
            if head.motion == .run { look.roll = head.angles.roll }
        case .turnLeft, .turnRight:
            look.yaw += (turn / 8).clamped(-10 * degree...10 * degree)
            look.pitch = nod + (nodsWhileTurning(at: yaw) ? 7 : 6) * degree
        case .look:
            look.roll = hasEnemy ? 0 : head.angles.roll
            look.yaw = hasEnemy ? yaw : head.angles.yaw + 30 * degree
            look.pitch = hasEnemy ? base / 2 + 7 * degree : nod + 8 * degree
        default: break
        }
        look.pitch = look.pitch.clamped(-80 * degree...80 * degree)
        return look
    }

    /// Two of the 32 parts of a whole turn, half of which repeat the other half, in which he looks lower.
    private static func nodsWhileTurning(at yaw: Float) -> Bool {
        [0, 5].contains((GroanerMovement.units(yaw) >> 7) & 15)
    }

    // MARK: - Shaking

    /// vcSetDataToVwSystem. The view is never quite still.
    ///
    /// The original adds the last part to single numbers of the matrix. That also bends the picture by less than half a
    /// pixel, which is left out here.
    static func shaking(_ angles: ViewAngles, at seconds: Double) -> ViewAngles {
        /// Up to so many of the 4096 units of a turn, from two waves.
        func wave(_ units: Float, _ first: Double, _ second: Double) -> Float {
            let degree = Double.pi / 180
            return units / 2 * Float(cos(first * degree * seconds) + cos(second * degree * seconds))
        }

        let unit = Float.pi / 2048
        let shake = ViewAngles(
            yaw: wave(2, 40, 160) * unit, pitch: -wave(4, 50, 80) * unit,
            // Q12 numbers of the matrix instead of angles.
            roll: (wave(12, 50, 50) - wave(12, 60, 160)) / 2 / 4096)
        return ViewAngles(rotation: angles.rotation * shake.rotation)
    }
}
