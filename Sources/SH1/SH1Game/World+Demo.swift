import SH1Assets

/// The demos of the main menu.
extension World {
    /// Whether a recording plays instead of the player.
    package var isDemo: Bool { demo != nil }
    /// Demo_StateGet: whether the recording has ended, or Harry is dead.
    package var isDemoOver: Bool { demo?.isOver == true || isDemo && gameOver != nil }

    /// The screen that a record has to fit. The game changes it as the picture is black.
    private var demoScreen: DemoRecording.Screen { mapScreen == nil ? .game : .paperMap }

    /// Demo_Start. The world has to come from the save of the recording.
    package mutating func play(_ recording: DemoRecording) {
        demo = DemoPlayback(recording)
        random = CombatRandom(seed: recording.initialSeed)
        takeDemoOptions()
    }

    /// Goes on with the demo that has led here from another map.
    package mutating func continueDemo(of departed: World) {
        demo = departed.demo
        demo?.arrive()
        random = departed.random
        takeDemoOptions()
    }

    /// A demo is played with the options of its recording.
    private mutating func takeDemoOptions() {
        followOptions()
        encounter?.scene.arms.input.trigger.keepsPresses = false
        recallEnemies()
    }

    /// One tick for each update of the original, whose length the recording knows.
    mutating func advanceDemo(seconds: Double) {
        demo?.wait(seconds)
        while !isDemoOver {
            let shown = demoScreen, holds = screen.isCovering || holdsFrames
            guard demo?.advance(on: shown, holds: holds) == true else { return }

            let input = demo?.input, raw = demo?.step.delta ?? 0
            press(input)
            tick(
                raw: raw, dt: Float(raw) / 4096, controls: input?.controls ?? [], stick: .neutral,
                running: input?.running == true, locked: inCutscene)
        }
    }

    /// Presses what the update has recorded, and lets go of everything else.
    private mutating func press(_ input: DemoReplay.Input?) {
        let last = demo?.lastInput, controls = input?.controls ?? []
        random.restoreDemoSeed(demo?.seed)
        readDirections(controls)
        menuInput.point(controls, stick: .neutral)
        for button in MenuButton.allCases {
            menuInput.set(button, down: input?.menuButtons.contains(button) == true)
        }

        combatKey(.aim, down: input?.aiming == true)
        combatKey(.attack, down: input?.action == true)
        if input?.action == true && last?.action != true { interact() }
        if input?.light == true && last?.light != true { toggleFlashlight() }
    }
}
