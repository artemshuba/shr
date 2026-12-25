import SH1Assets
import simd

/// How far the fight with the Incubator in MAP7_S03 has got. The scene of its end runs in Combat Test without an event.
struct IncubatorFight: Sendable {
    /// The movies that follow the scene.
    enum Movie: Int, Sendable { case first, last }

    enum Stage: Sendable {
        case fights
        indirect case dies(IncubatorDeathScene)
        case shows(Movie)
        case over
    }

    var stage = Stage.fights
    /// The light around the boss. Nil before the first frame.
    var halo: Halo?
    /// The joint of the boss that the light follows, `D_800F4B30`. It stays when nothing else is left. Native Q12
    var bossJoint = SIMD3<Int>.zero

    /// Whether Harry has lost his controls.
    var isInScene: Bool {
        switch stage {
        case .fights, .over: false
        case .dies, .shows: true
        }
    }

    /// The scene that has the whole picture.
    var finale: IncubatorDeathScene? {
        if case .dies(let scene) = stage { return scene }
        return nil
    }
    /// The movie that is on, or the one that comes next.
    var movie: Movie {
        switch stage {
        case .fights, .dies: .first
        case .shows(let movie): movie
        case .over: .last
        }
    }
}
