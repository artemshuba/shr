import SH1Assets

/// A boss that the functions of its map move in the scenes around the fight: ``StagedEnemy``.
protocol SceneBoss: CombatEnemy {
    static var staged: StagedEnemy { get }

    /// Whether the fight, or its first half, has come to the scene that follows.
    var awaitsScene: Bool { get }

    /// The scene in the middle of the fight is over.
    ///
    /// - Parameter actor: How the scene has left the boss.
    mutating func goOn(from actor: ProgramActor)
}

extension SceneBoss {
    /// Most fights have no scene in between.
    mutating func goOn(from actor: ProgramActor) {}
}

extension Twinfeeler: SceneBoss {
    static let staged = StagedEnemy.twinfeeler

    var awaitsScene: Bool { control.state == .gone }
}

extension Floatstinger: SceneBoss {
    static let staged = StagedEnemy.floatstinger

    var awaitsScene: Bool { control.isDefeated }
}

extension MonsterIncubator: SceneBoss {
    static let staged = StagedEnemy.monsterIncubator

    var awaitsScene: Bool { control.isBeaten }
}

extension Incubus: SceneBoss {
    static let staged = StagedEnemy.incubus

    var awaitsScene: Bool { control.phase == .hovers }
}

extension MonsterCybil: SceneBoss {
    static let staged = StagedEnemy.monsterCybil

    var awaitsScene: Bool { !isAlive || control.phase == .waits }

    mutating func goOn(from actor: ProgramActor) {
        let place = CombatSpace.native(actor.position)
        resume(at: [place.x, place.z], yaw: actor.yaw)
    }
}
