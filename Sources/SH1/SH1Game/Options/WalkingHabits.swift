/// What the extra options change about the way Harry walks.
struct WalkingHabits: Equatable, Sendable {
    /// `extraWalkRunCtrl`: he runs without the button instead of with it.
    var reversesRun = false
    /// `extraRetreatTurn`: the directions turn him the same way forward and backward.
    var reversesRetreat = false

    init() {}

    init(_ options: GameOptions) {
        reversesRun = options.reversesRun
        reversesRetreat = options.reversesRetreat
    }
}
