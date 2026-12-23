import SH1Assets

/// Distances that depend on the light. All are Q12.
struct StalkerSenses {
    /// Sight in Stalker_Control_3 and Stalker_Control_4.
    let chasing, wandering: EnemySight
    /// Sight in Stalker_Control_8, the same in every direction.
    let rising: EnemySight
    /// Harry counts as close within this distance.
    let near: Int
    /// Twice this far from Harry it gives up.
    let far: Int

    /// The first two maps of the school pass `short`. It does not matter in daylight.
    init(_ light: EnemyLight, short: Bool = false) {
        switch light {
        case .day:
            chasing = EnemySight(base: 30720, reach: 30720, power: 1)
            wandering = chasing
            rising = EnemySight(base: 30720, reach: 0, power: 1)
            near = 22528
            far = 61440
        case .lamp where short:
            chasing = EnemySight(base: 24576, reach: 24576, power: 1)
            wandering = EnemySight(base: 49152, reach: 0, power: 1)
            rising = EnemySight(base: 24576, reach: 0, power: 1)
            near = 18432
            far = 49152
        case .lamp:
            chasing = EnemySight(base: 32768, reach: 32768, power: 1)
            wandering = EnemySight(base: 65536, reach: 0, power: 1)
            rising = EnemySight(base: 32768, reach: 0, power: 1)
            near = 24576
            far = 65536
        case .dark:
            chasing = EnemySight(base: 1638, reach: 1638, power: 2)
            wandering = chasing
            rising = EnemySight(base: 1638, reach: 0, power: 2)
            near = short ? 4096 : 4915
            far = 3276
        }
    }

    /// func_80070360. Harry's noise against the distance to him, or to the
    /// point where he is expected. `keenness` is Q12.
    static func hears(_ noise: Int, at distance: Int, keenness: Int) -> Bool {
        (keenness * noise) >> 12 > distance >> 8
    }
}
