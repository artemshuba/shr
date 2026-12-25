import SH1Assets
import simd

/// How far one of the last fights in MAP7_S03 has got. The scenes of its end run in Combat Test without an event.
struct LastFight: Sendable {
    enum Boss: Sendable { case incubator, incubus }

    /// The event flags of MAP7_S03 that the end sets.
    enum Flag {
        /// The boss has no health left. The scenes wait for it, and the one of the Incubator ends the song.
        static let incubatorIsBeaten = 582, incubusIsBeaten = 578
        /// The scenes are over: that of the Incubator, that of the Incubus and the escape.
        static let incubatorHasDied = 586, incubusHasDied = 579, hasEscaped = 585
        /// Nothing but movies follows.
        static let isOver = 587
        /// The song changes with the scenes: as the woman appears, as she kneels, and as Harry leaves her behind.
        static let womanAppears = 592, womanKneels = 593, songEnds = 575
    }

    enum Stage: Sendable {
        case fights
        case plays(any LastScene)
        case shows(LastMovie)
        case over
    }

    let boss: Boss
    var stage = Stage.fights
    /// The light around the boss. Nil before the first frame, and in the fight with the Incubus.
    var halo: Halo?
    /// The joint of the Incubator that the light follows, `D_800F4B30`. It stays when nothing else is left, and the
    /// Incubus never moves it. Native Q12
    var bossJoint = SIMD3<Int>.zero
    /// The steps that the scene has gone through since the last frame of the original.
    var passedSteps = [Int]()
    /// The movie that is on, or the one that comes next.
    var movie: LastMovie

    /// Whether Harry has lost his controls.
    var isInScene: Bool {
        switch stage {
        case .fights, .over: false
        case .plays, .shows: true
        }
    }

    /// The event flag that ends the fight.
    var beatenFlag: Int { boss == .incubator ? Flag.incubatorIsBeaten : Flag.incubusIsBeaten }
    /// All that the end leaves behind.
    var endFlags: [Int] {
        switch boss {
        case .incubator:
            [Flag.incubatorHasDied, Flag.isOver, LastMovie.farewell.shownFlag, LastMovie.ending.shownFlag]
        case .incubus:
            [
                Flag.incubusHasDied, LastMovie.ruin.shownFlag, Flag.songEnds, Flag.hasEscaped, Flag.isOver,
                LastMovie.escape.shownFlag, LastMovie.ending.shownFlag,
            ]
        }
    }

    /// The scene that has the whole picture.
    var scene: (any LastScene)? {
        if case .plays(let scene) = stage { return scene }
        return nil
    }

    init(_ boss: Boss) {
        self.boss = boss
        movie = boss == .incubator ? .farewell : .ruin
    }
}
