import SH1Assets

/// One half of Cybil. The legs and the upper half each have an animation of their own.
struct MonsterCybilHalf: Sendable {
    private(set) var act = MonsterCybilAct.walk
    /// model.stateStep is still 0. The motion of the act has not begun.
    private(set) var isNew = true
    var playback: EnemyPlayback<MonsterCybilMotion>

    init(tracks: EnemyTracks<MonsterCybilMotion>) {
        playback = EnemyPlayback(.walk, tracks: tracks)
    }

    var key: Int { playback.key }

    /// The act starts over with the next update that looks at it, even if it is the same one.
    mutating func turn(to act: MonsterCybilAct) {
        self.act = act
        isNew = true
    }

    /// Blends into the motion of the act once.
    ///
    /// - Returns: Whether it has just begun.
    @discardableResult mutating func begin() -> Bool {
        guard isNew else { return false }

        isNew = false
        playback.link(act.motion)
        return true
    }

    /// Blends into a motion that no act has, once.
    mutating func begin(_ motion: MonsterCybilMotion) {
        guard isNew else { return }

        isNew = false
        playback.link(motion)
    }

    /// Starts a motion at one of its keys once.
    mutating func begin(_ motion: MonsterCybilMotion, time: Int) {
        guard isNew else { return }

        isNew = false
        playback.start(motion, time: time)
    }

    func plays(_ motion: MonsterCybilMotion) -> Bool { playback.motion == motion && playback.active }
}
