/// How far a puppet sees Harry in each light and how well it hears him. All values are Q12.
struct PuppetSenses {
    /// It stays aware of Harry this long after it heard him.
    static let memory = 4096

    let sight: EnemySight
    let keenness: Int

    /// `scale` belongs to the puppet's kind.
    init(_ light: EnemyLight, scale: Int) {
        let (base, reach, keenness) =
            switch light {
            case .day: (12288, 12288, 2048)
            case .lamp: (16384, 20480, 2048)
            case .dark: (2048, 0, 4915)
            }
        sight = EnemySight(base: (base * scale) >> 12, reach: (reach * scale) >> 12, squared: true)
        self.keenness = keenness
    }
}
