/// One simulation update. The controller reads the incoming pose, then
/// advances it. The display can present any number of updates together.
struct CombatStep: Sendable {
    let delta: Int  // Q12 seconds passed to the outer update
    let control: Int  // Q12 time at the shared input / AI poll, zero between polls
    let gravityQ12: Int  // downward change in m/s
    var gravity: Float { Float(gravityQ12) / 4096 }
    let frames: Double  // elapsed time in native 120 Hz animation units
    var seconds: Float { Float(frames) / 120 }

    // MainLoop converts horizontal scanlines to Q12 seconds and velocity.
    private static let linesPerInterval = 15_780 / 60
    private static let maximumLines = 4 * linesPerInterval
    private static let secondsScale = 1063
    private static let gravityScale = 10419
    /// Q12 m/s for each second, before the original turns it into ``gravityScale``.
    private static let gravity: Float = 9.8 * 4096

    init(demoInterval: Int) {
        self.init(vCount: demoInterval * Self.linesPerInterval)
    }

    // MainLoop, normal play. The game samples the same horizontal count
    // for both conversions. A frozen update has zero effective time.
    init(vCount: Int) {
        let lines = min(Self.maximumLines, max(0, vCount))
        delta = (lines * Self.secondsScale) >> 12
        control = delta
        gravityQ12 = (lines * Self.gravityScale) >> 12
        frames = Double(delta * 120) / 4096
    }

    /// A step of the story's own controls, which count in seconds. At 120 Hz it falls like one of an encounter.
    init(seconds: Float) {
        delta = Int((seconds * 4096).rounded())
        control = 0
        gravityQ12 = Int((seconds * Self.gravity).rounded())
        frames = Double(seconds) * 120
    }

    // Tests supply the exact schedule of a reference run, and its gravity if that is not the one of 120 Hz.
    init(delta: Int, control: Int, gravity: Int = 335) {
        self.delta = delta
        self.control = control
        gravityQ12 = gravity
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
