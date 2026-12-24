import SH1Assets

/// What one worm does, and how loud all three should be. Bloodsucker_Control_2 to 4.
///
/// The original compares Harry's X with two lines across the storeroom, -140.75 and -140.5 m. All worms sit at
/// -143.25 m and face along X, so SHR measures his distance along the way that the worm faces.
struct BloodsuckerControl: Sendable {
    /// model.controlState. The first state only plays a scene of the ending.
    enum State: Int, Sendable {
        case calm = 2, roused
        /// The blood pack is on its way down.
        case drinking
    }

    /// Q12 2.5 m
    private static let rouseDistance = 10240
    /// Q12 2.75 m
    private static let calmDistance = 11264

    let worm: Int
    private(set) var state: State
    private(set) var playback: EnemyPlayback<BloodsuckerMotion>
    /// timer_F0, the level that the lasting sound moves to. Q12
    private(set) var loudness = 0

    init(worm: Int, spawn: BloodsuckerSpawn, tracks: EnemyTracks<BloodsuckerMotion>) {
        self.worm = worm
        state = .calm
        playback = EnemyPlayback(BloodsuckerMotion(spawn == .fed ? .feed : .sway, worm: worm), tracks: tracks)
        if spawn == .bloodPack { receiveBlood() }
    }

    /// The event with the blood pack writes control 4 into all three worms.
    mutating func receiveBlood() {
        state = .drinking
    }

    /// - Parameter distance: How far Harry is ahead of the worm, along the way that it faces. Q12
    mutating func act(distance: Int) {
        switch state {
        case .calm:
            settle()
            if distance < Self.rouseDistance { state = .roused }
            loudness = 1228
        case .roused:
            rouse()
            if distance > Self.calmDistance { state = .calm }
            loudness = 4096
        case .drinking:
            drink()
            loudness = playback.active ? 1228 : 3072
        }
    }

    mutating func animate(delta: Int, tracks: EnemyTracks<BloodsuckerMotion>) {
        playback.advance(delta: delta, tracks: tracks)
    }

    /// Whether the worm is at an act, or on its way into it.
    func isAt(_ act: BloodsuckerMotion.Act) -> Bool {
        playback.motion == BloodsuckerMotion(act, worm: worm)
    }

    private mutating func settle() {
        if playback.active && isAt(.thrash) { link(.sway) }
    }

    /// A fed worm never leaves its loop, so Harry can pass.
    private mutating func rouse() {
        if playback.active && isAt(.sway) { link(.thrash) }
    }

    private mutating func drink() {
        if !isAt(.swallow) && !isAt(.feed) { link(.swallow) }
    }

    private mutating func link(_ act: BloodsuckerMotion.Act) {
        playback.link(BloodsuckerMotion(act, worm: worm))
    }
}
