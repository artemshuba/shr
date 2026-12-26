import SHCore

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
}
