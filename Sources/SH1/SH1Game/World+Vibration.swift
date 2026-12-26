import SH1Assets

/// What Harry feels, in the hands of the player.
extension World {
    /// What the motors of the controller do now.
    package var motors: MotorLevels { activeOptions.vibrates ? vibration.motors : .off }

    /// Vibration_Update, once for each tick. It goes on in menus and scenes, and only waits for a movie.
    mutating func shake(raw: Int) {
        for request in encounter?.scene.takeShakes() ?? [] { vibration.play(request) }
        guard movieFrame == nil else {
            vibration.pause()
            return
        }

        // SysState_Gameplay_Update
        if !inCutscene, let health = encounter?.scene.injury.health,
            let script = VibrationScript.heartbeat(health: health)
        {
            vibration.play(Vibration.Request(script: script))
        }
        vibration.advance(raw: raw)
    }
}
