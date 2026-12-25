import SH1Assets

/// The names of the people who have made the game, between the last scene and the last movie: `GameState_Credits`.
extension World {
    /// The song starts under the end of the scene.
    mutating func playEndingSong() {
        guard let ending = visit?.ending, let roll = visit?.story.staffRoll(), roll.endings.indices.contains(ending)
        else { return }

        call(roll.endings[ending].song)
    }

    mutating func showStaffRoll(isWhite: Bool) {
        guard let ending = visit?.ending, let roll = visit?.story.staffRoll(), roll.endings.indices.contains(ending)
        else { return }

        staffRoll = StaffRollScene(roll, ending: roll.endings[ending], isWhite: isWhite)
        presses = []
    }

    mutating func advanceStaffRoll(raw: Int) {
        guard var scene = staffRoll else { return }

        visit?.voiceTime -= Double(raw) / 4096
        tickMusic(isDead: false)
        let skips = takePresses().contains(.skip) && hasSeenEnding
        let effects = scene.tick(
            raw: raw, isPlaying: (visit?.voiceTime ?? 0) > 0, isCovered: screen.isBlack, skips: skips)
        staffRoll = scene
        for effect in effects {
            switch effect {
            case .stopMusic: storyMusic?.fadeOut()
            case .stopSong: stopVoice()
            case .reveal: screen.start(.reveals, speed: StaffRollScene.fadeSpeed, isWhite: scene.isWhite)
            case .cover: screen.start(.covers, speed: StaffRollScene.fadeSpeed)
            case .end: staffRoll = nil
            }
        }
    }

    /// `extraOptionsEnabled`: whether the player has already come to this ending in another game.
    private var hasSeenEnding: Bool { visit?.ending.map { saveCard.hasSeen(ending: $0) } ?? false }
}
