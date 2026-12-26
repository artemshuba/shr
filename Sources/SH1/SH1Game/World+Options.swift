import SHCore
import simd

/// What the options change in the game.
extension World {
    /// The options that count now. A demo has those of its recording.
    package var activeOptions: GameOptions { demo?.options(over: options) ?? options }

    /// Gives the options to Harry and to his fight.
    mutating func followOptions() {
        let options = activeOptions
        player.habits = WalkingHabits(options)
        encounter?.scene.follow(options)
        encounter?.scene.arms.rules.extraAutoAiming = !options.aimsForPlayer
    }

    /// Whether the camera shows what lies in front of Harry: `extraViewCtrl` turns the button around.
    func looksAhead(_ controls: Set<Control>) -> Bool {
        controls.contains(.farView) != activeOptions.reversesView
    }

    /// What the camera shows then.
    var farViewMode: FarView {
        guard activeOptions.usesSelfView else { return .ahead }
        guard let (low, high) = map.area?.noSelfView else { return .selfView }

        let place = SIMD2(player.position.x, player.position.z)
        return all(place .>= low) && all(place .<= high) ? .nothing : .selfView
    }

    /// Adds the head of Harry for a camera that follows it.
    func withHead(_ subject: CameraSubject, farView: Bool = false) -> CameraSubject {
        guard roadCamera.followsHead(farView: farView, mode: farViewMode) else { return subject }

        var subject = subject
        subject.head = player.isStaged ? nil : encounter?.scene.head(of: player)
        subject.head = subject.head ?? harryBones[HeadView.bone].map { HeadView($0, motion: player.baseMotion) }
        return subject
    }
}
