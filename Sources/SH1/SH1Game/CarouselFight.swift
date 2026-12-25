/// How far the fight on the merry-go-round of MAP6_S04 has got. Its scenes run in Combat Test without an event.
struct CarouselFight: Sendable {
    enum Stage: Sendable {
        case fights
        case disarms(DisarmScene)
        /// Cybil has no health left, and the picture turns black.
        case ends
        /// The movie of Cybil's end is on.
        case shows
        indirect case dies(CybilDeathScene)
        case over
    }

    var stage = Stage.fights
    var camera = OrbitCamera()

    /// Whether Harry has lost his controls.
    var isInScene: Bool {
        switch stage {
        case .fights, .over: false
        case .disarms, .ends, .shows, .dies: true
        }
    }

    /// The scene of her death, which has the whole picture.
    var finale: CybilDeathScene? {
        if case .dies(let scene) = stage { return scene }
        return nil
    }
}
