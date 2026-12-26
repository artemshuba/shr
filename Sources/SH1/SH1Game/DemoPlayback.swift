import SH1Assets

/// A demo that plays the world instead of the player: Demo_Update and the part of MainLoop for it.
struct DemoPlayback: Sendable {
    /// The blanks of a PAL television in a second. A record counts how many of them its picture stays.
    private static let blankRate = 50.0
    /// What an update without a record lasts, and `g_IntervalVBlanks` in the world and in a menu.
    private static let emptyInterval = 1, worldBlanks = 2, menuBlanks = 1

    /// Game_NpcRoomInitSpawn lets no enemy in after a picture that stayed this many blanks.
    private static let slowInterval = 4

    /// Demo_DemoRandSeedAdvance, from one update to the next without a record.
    private static let seedOffset: UInt32 = 0x3C6E_F35F

    private let recording: DemoRecording
    /// `g_Demo_DemoStep`
    private(set) var record = 0
    /// Nil for an update that the demo leaves to itself.
    private(set) var input: DemoReplay.Input?
    /// What the update before it had.
    private(set) var lastInput: DemoReplay.Input?
    /// What every part of the last update starts its random numbers from.
    private(set) var seed: UInt32
    /// The time of the last update for the world.
    private(set) var step = CombatStep(demoInterval: emptyInterval)
    /// Whether enemies can appear in the last update.
    private(set) var admitsEnemies = true
    /// Whether the picture was going black before the last update.
    private var held = false
    /// Seconds that the picture of the last update stays, and how long it has been there.
    private var length = 0.0, elapsed = 0.0

    init(_ recording: DemoRecording) {
        self.recording = recording
        seed = recording.initialSeed
    }

    var isFirstUpdate: Bool { record <= 1 }
    var isOver: Bool { record >= recording.frames.count }
    /// How much of the time of the last update is over.
    var fraction: Float { length > 0 ? Float(min(1, elapsed / length)) : 1 }

    /// Demo_GameGlobalsUpdate: the options are those of the recording, but for the picture and the sound.
    func options(over own: GameOptions) -> GameOptions {
        var options = GameOptions()
        options.aimsForPlayer = !recording.bindings.extraAutoAiming
        options.screenX = own.screenX
        options.screenY = own.screenY
        options.isMono = own.isMono
        options.musicVolume = 0
        options.effectsVolume = own.effectsVolume
        options.vibrates = false
        options.brightness = own.brightness
        options.language = own.language
        return options
    }

    /// Lets time pass.
    mutating func wait(_ seconds: Double) { elapsed += seconds }

    /// Another room is there. Its loading screen is over, and with it the black picture that held the records.
    mutating func arrive() { held = false }

    /// Takes the next record as soon as the picture before it has had its time.
    ///
    /// - Parameters:
    ///   - screen: What the player would see.
    ///   - holds: Whether the picture goes black. The records wait until it comes back.
    /// - Returns: Whether the world goes on.
    mutating func advance(on screen: DemoRecording.Screen, holds: Bool) -> Bool {
        guard !isOver, elapsed >= length else { return false }

        // Demo_Update sees a fade one update late, both as it begins and as it ends.
        let waits = held
        held = holds
        elapsed -= length
        lastInput = input
        input = nil
        seed &+= Self.seedOffset
        var interval = Self.emptyInterval
        if !waits {
            let frame = recording.frames[record]
            record += 1
            // The original goes on without the buttons of a record that belongs to another screen.
            if frame.expected == screen {
                input = try? DemoReplay.Input(record, frame, recording.bindings)
                seed = input?.seed ?? seed
                interval = frame.interval
            }
        }
        step = CombatStep(demoInterval: interval)
        admitsEnemies = interval < Self.slowInterval
        length = Double(max(interval, screen == .game ? Self.worldBlanks : Self.menuBlanks)) / Self.blankRate
        return true
    }
}
