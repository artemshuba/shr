/// The world around a puppet while its control runs.
struct PuppetScene {
    let view: PuppetView
    /// The puppet's own native Q12 position.
    let position: SIMD3<Int>
    let probe: any PursuitProbe
    /// The street hides Harry. Only asked while he is within sight.
    let hidden: () -> Bool
    let cry: (PuppetCry) -> Void

    var delta: Int { view.step.delta }
    var poll: Bool { view.step.control > 0 }

    /// Harry as seen from the puppet when it faces `yaw`.
    func bearing(yaw: Int) -> EnemyBearing { EnemyBearing(view.point &- position, yaw: yaw) }
}
