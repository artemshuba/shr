import Foundation
import SHCore

/// Turns a direction on screen into a heading in the world.
///
/// The road camera swings behind Harry as he turns. Following it all the time would
/// make him circle, so a steady direction keeps the view it started from. Only the
/// diagonals follow the camera, slowly, which steers him along a curve.
struct CameraSteering: Sendable {
    private struct Hold: Sendable {
        var view: Float
        let angle: Float
        let followsCamera: Bool
    }

    /// Nearly straight ahead, and across the screen or toward the camera.
    private static let straight: Float = 20 * .pi / 180
    private static let sideways: Float = 75 * .pi / 180
    /// A direction this far from where a hold began asks for a new one.
    private static let release: Float = 30 * .pi / 180
    /// The camera turns at most 0.7 of a turn per second. A larger step is a cut.
    private static let cut: Float = 15 * .pi / 180

    /// How fast a diagonal bends the path, in radians per second.
    private static let bend: Float = .pi / 3

    private var hold: Hold?
    private var previousShot: Float?

    /// - Parameters:
    ///   - shot: The yaw of the automatic camera, which shows its cuts.
    ///   - look: The player's own offset from the shot.
    mutating func heading(for intent: MoveIntent?, shot: Float, look: Float, seconds dt: Float) -> MoveHeading? {
        let previous = previousShot ?? shot
        previousShot = shot
        guard let intent else {
            hold = nil
            return nil
        }

        let view = shot + look
        var hold = hold.flatMap { abs((intent.angle - $0.angle).wrapped) > Self.release ? nil : $0 }
        if abs((shot - previous).wrapped) > Self.cut {
            hold = Hold(view: hold?.view ?? previous + look, angle: intent.angle, followsCamera: false)
        } else if let current = hold, current.followsCamera {
            let step = Self.bend * dt
            hold?.view += (view - current.view).wrapped.clamped(-step...step)
        }

        let isDiagonal = (Self.straight...Self.sideways).contains(abs(intent.angle))
        let active = hold ?? Hold(view: view, angle: intent.angle, followsCamera: isDiagonal)
        self.hold = active
        return MoveHeading(yaw: (active.view + intent.angle).wrapped, stick: intent.stick)
    }

    /// The player turned the view, so a held direction turns with it.
    mutating func turnView(by angle: Float) {
        hold?.view += angle
    }
}
