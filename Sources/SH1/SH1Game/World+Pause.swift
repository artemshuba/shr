import SH1Assets

/// SysState_GamePaused: `g_DeltaTime` is zero, while the clock of the player, the motors and the music go on.
extension World {
    /// What a pause shows. Nil while the game goes on.
    package var pauseScreen: PauseScreen? {
        if case .paused(let screen) = menu?.page { return screen }
        return nil
    }
    package var isPaused: Bool { pauseScreen != nil }

    /// Harry goes on from the same pose, with whatever the player holds then.
    mutating func pause() {
        show(.paused(PauseScreen()))
        previousStep = nil
    }

    mutating func advance(_ incoming: PauseScreen, raw: Int) {
        var page = incoming
        let isOver = page.tick(raw: raw, presses: menuInput.takePresses())
        menu?.page = .paused(page)
        if isOver { leaveMenu() }
    }
}
