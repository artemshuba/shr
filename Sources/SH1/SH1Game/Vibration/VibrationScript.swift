/// The vibrations of the game, by their numbers in `e_VibScriptIdx`.
package enum VibrationScript: Int, CaseIterable, Sendable {
    case clearAll = 4
    case gunshot, strike, slash
    /// `VibScriptIdx_Unk8` and `VibScriptIdx_Unk18`. Two short blows of a scene.
    case blows
    case rumble, damage
    case heartbeatUnder60 = 12, heartbeatUnder50, heartbeatUnder40, heartbeatUnder30, heartbeatUnder20, heartbeatStops
    case otherBlows, stumble
    case engine = 21

    /// Q12 points of health that one row of the choice in `SysState_Gameplay_Update` covers.
    private static let healthStep = 10 * 4096

    /// Shots add up. Anything else waits until the same one is over.
    var stacks: Bool { self == .gunshot || self == .engine }
    /// The heartbeats count as one.
    var group: Self {
        (Self.heartbeatUnder60.rawValue...Self.heartbeatStops.rawValue).contains(rawValue) ? .heartbeatUnder60 : self
    }
    /// After it the heart stands still for good, and no other heartbeat begins.
    var staysSilent: Bool { self == .heartbeatStops }

    /// Nil for the engine, which runs for one update at the given strength.
    var wave: VibrationWave? { Self.waves[self] }

    /// The heartbeat of `SysState_Gameplay_Update`. Nil while Harry is well.
    ///
    /// - Parameter health: Q12
    static func heartbeat(health: Int) -> Self? {
        switch (max(health, 0) + healthStep - 1) / healthStep {
        case 0: .heartbeatStops
        case 1, 2: .heartbeatUnder20
        case 3: .heartbeatUnder30
        case 4: .heartbeatUnder40
        case 5: .heartbeatUnder50
        case 6: .heartbeatUnder60
        default: nil
        }
    }

    /// `g_VibScript_Steps`
    private static let waves: [Self: VibrationWave] = {
        let blows = VibrationWave([255, 255, 255, 0, 0, 255, 255, 255], ticksPerSample: 12, duration: 96)
        return [
            .gunshot: VibrationWave([168, 224, 224, 196, 168, 84], ticksPerSample: 9, duration: 45),
            .rumble: VibrationWave([80, 40, 60, 20, 70, 30, 50, 10, 80], ticksPerSample: 48, duration: 384),
            .damage: VibrationWave([192, 96, 144, 48, 168, 72, 192], ticksPerSample: 24, duration: 144),
            .strike: VibrationWave([200, 200, 200, 175, 150, 75], ticksPerSample: 15, duration: 90),
            .slash: VibrationWave(
                [160, 160, 140, 70, 60, 50, 40, 30, 20, 10], ticksPerSample: 15, duration: 150, isSmooth: true),
            .blows: blows,
            .otherBlows: blows,
            .stumble: VibrationWave([128, 128, 0, 128, 128], ticksPerSample: 15, duration: 75),
            .heartbeatUnder60: heartbeat([4, 14, 15], duration: 600),
            .heartbeatUnder50: heartbeat([4, 9, 10], duration: 480),
            .heartbeatUnder40: heartbeat([3, 8, 9], duration: 420),
            .heartbeatUnder30: heartbeat([2, 7, 8], duration: 360),
            .heartbeatUnder20: heartbeat([2, 7, 8], duration: 270),
            .heartbeatStops: heartbeat(
                [2, 7, 8, 27, 32, 33, 56, 61, 62, 88, 95, 96, 128, 135, 136, 176], duration: 2880),
        ]
    }()

    private static func heartbeat(_ beats: Set<Int>, duration: Int) -> VibrationWave {
        VibrationWave(beats: beats, ticksPerSample: 15, duration: duration)
    }
}
