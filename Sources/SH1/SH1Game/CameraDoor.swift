import Foundation
import simd

/// VC_MV_THROUGH_DOOR. The camera stays in a doorway behind Harry until he has walked into the room.
///
/// The original also turns this view with Harry's head from up close, vcMixSelfViewEffectToWatchTgtPos. That part is
/// missing here. No door of MAP0_S00 asks for this camera.
struct CameraDoor: Sendable {
    /// How far the camera moves in the doorway while Harry looks around, in metres.
    struct Sway: Sendable {
        /// How far Harry turns before the camera moves forward.
        let slack: Float
        let forward, back, side: Float

        static let standard = Self(slack: .pi / 4, forward: 0.75, back: 0.7, side: 0.6)
        /// For the narrow rooms of the hospital and the last maps, ER2, HP and HU.
        static let narrow = Self(slack: .pi / 12, forward: 0.85, back: 0.6, side: 0.7)
    }

    /// Metres above the floor.
    private static let height: Float = 1.95
    /// Metres behind Harry in the first picture.
    private static let firstRetreat: Float = 1.3
    /// The shot ends this many metres into the room, or this far off the way in beyond the threshold.
    private static let reach: Float = 2.3, threshold: Float = 0.5, turnLimit = Float.pi * 70 / 180
    /// The shot also ends for an enemy this close, in Q12 metres, after some seconds.
    private static let enemyDistance = 4915, patience: Float = 1.2
    /// How much of the view goes far ahead of Harry at first.
    private static let farShare: Float = 0.9

    private let place: SIMD2<Float>
    private let yaw: Float
    private let sway: Sway
    private var elapsed: Float = 0
    private var isFirst = true
    let eyeHeight: Float

    init(_ subject: CameraSubject, sway: Sway) {
        place = subject.center
        yaw = subject.yaw
        eyeHeight = subject.floor + Self.height
        self.sway = sway
    }

    /// vcRetThroughDoorCamEndF.
    mutating func isOver(for subject: CameraSubject, seconds dt: Float) -> Bool {
        elapsed += dt
        let distance = simd_distance(subject.center, place)
        if elapsed > Self.patience, let enemy = subject.enemy, enemy.distance < Self.enemyDistance { return true }

        return distance > Self.reach || (distance > Self.threshold && turn(of: subject) > Self.turnLimit)
    }

    /// vcRetFarWatchRate, from 0 to 1.
    func farShare(for subject: CameraSubject) -> Float {
        let distance = simd_distance(subject.center, place)
        let share = Self.farShare * max(0, 1 - distance / Self.reach)
        guard distance > Self.threshold else { return share }

        return share * max(0, 1 - turn(of: subject) / Self.turnLimit)
    }

    /// vcMakeIdealCamPosForThroughDoorCam.
    mutating func idealPosition(for subject: CameraSubject) -> SIMD2<Float> {
        defer { isFirst = false }
        let ahead = SIMD2<Float>.forward(yaw), right = SIMD2(-ahead.y, ahead.x)
        guard !isFirst else { return place - ahead * Self.firstRetreat }

        let look = (subject.yaw - yaw).wrapped
        let excess = max(0, abs(look) - sway.slack) * .pi / (.pi - sway.slack)
        return place + ahead * (sway.forward - sway.back * cos(excess)) - right * (sway.side * sin(look))
    }

    /// Between the way Harry came and the way he looks.
    private func turn(of subject: CameraSubject) -> Float {
        abs((subject.yaw - (subject.center - place).yaw).wrapped)
    }
}
