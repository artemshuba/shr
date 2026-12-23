/// One simulation update. The controller reads the incoming pose, then
/// advances it. The display can present any number of updates together.
struct CombatStep: Sendable {
    let delta: Int             // Q12 seconds passed to the outer update
    let control: Int           // Q12 time at the shared input / AI poll, zero between polls
    let gravityQ12: Int        // downward change in m/s
    var gravity: Float { Float(gravityQ12) / 4096 }
    let frames: Double         // elapsed time in native 120 Hz animation units
    var seconds: Float { Float(frames) / 120 }

    // MainLoop, normal play. The game samples the same horizontal count
    // for both conversions. A frozen update has zero effective time.
    init(vCount: Int) {
        let lines = min(1052, max(0, vCount))
        delta = (lines * 1063) >> 12
        control = delta
        gravityQ12 = (lines * 10419) >> 12
        frames = Double(delta * 120) / 4096
    }

    // Tests supply the exact schedule of a reference run.
    init(delta: Int, control: Int) {
        self.delta = delta
        self.control = control
        gravityQ12 = 335
        frames = 1
    }
}

/// Native movement and interpolation run at 120 Hz. Slow controller
/// decisions use the same nominal PAL schedule for all actors, including
/// the first poll after a weapon, action or movement state change.
struct CombatClock: Sendable {
    private var phase = 0
    private var controls = EventClock(hz: 25)

    mutating func next(raw: Int) -> CombatStep {
        guard raw > 0 else { return CombatStep(vCount: 0) }
        phase += 25
        let poll = phase >= 120
        if poll { phase -= 120 }
        return CombatStep(delta: raw, control: poll ? controls.tick() : 0)
    }
}
