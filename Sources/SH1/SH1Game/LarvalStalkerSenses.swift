/// Distances that depend on the light. All are Q12.
struct LarvalStalkerSenses {
    let sight: EnemySight
    /// Within this distance it knows where Harry is, seen or not.
    let memory: Int
    /// Farther than this it only heads for him now and then.
    let far: Int
    /// Farther than this it loses interest.
    let limit: Int

    init(_ light: EnemyLight) {
        let (base, reach) =
            switch light {
            case .day: (10240, 32768)  // 2.5 and 8 m
            case .lamp: (14336, 40960)  // 3.5 and 10 m
            case .dark: (2048, 6144)  // 0.5 and 1.5 m
            }
        sight = EnemySight(base: base, reach: reach, power: 4)
        memory = base * 2 + reach
        far = reach >> 1
        limit = reach * 2
    }
}
