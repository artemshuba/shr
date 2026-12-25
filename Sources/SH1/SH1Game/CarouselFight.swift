/// How far the fight on the merry-go-round of MAP6_S04 has got. Its scenes run in Combat Test without an event.
struct CarouselFight: Sendable {
    enum Stage: Sendable {
        case fights
        case disarms(DisarmScene)
        /// Harry saves Cybil.
        indirect case rescues(CybilRescueScene)
        /// Cybil has no health left, and the picture turns black.
        case ends
        /// The movie of Cybil's end is on.
        case shows
        indirect case dies(CybilDeathScene)
        case over
    }

    var stage = Stage.fights
    var camera = OrbitCamera()
    /// The merry-go-round without Cybil, who has it otherwise.
    var ride = MerryGoRound()
    /// D_800ED5B8. The wheelchair is not there any more.
    var hasLostChair = false

    /// Whether Harry has lost his controls.
    var isInScene: Bool {
        switch stage {
        case .fights, .over: false
        case .disarms, .rescues, .ends, .shows, .dies: true
        }
    }

    /// The scene of her death, which has the whole picture.
    var finale: CybilDeathScene? {
        if case .dies(let scene) = stage { return scene }
        return nil
    }
    /// The scene of her rescue, which has it as well.
    var rescue: CybilRescueScene? {
        if case .rescues(let scene) = stage { return scene }
        return nil
    }
}
