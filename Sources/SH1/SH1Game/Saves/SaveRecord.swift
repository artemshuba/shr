import SH1Assets

/// A saved game as a file keeps it: `s_Savegame`. Only numbers, so that a change of the game leaves old saves alone.
package struct SaveRecord: Codable, Equatable, Sendable {
    /// `e_SaveLocationId` of the end of the game, which the next one begins from.
    static let nextFear = 24

    /// Such as `MAP1_S00`.
    let map: String
    /// `locationId`
    package let place: Int
    /// `savegameCount`: how often this game has been saved.
    package internal(set) var count: Int
    /// `gameplayTimer`
    package let seconds: Double
    let flags: [Int]
    /// Metres and radians in the renderer.
    let x, z, yaw: Float
    /// Q12.
    let health, healing: Int
    /// How many of each thing Harry has, by `e_InvItemId`. An empty gun is there with a zero.
    let items: [Int: Int]
    /// The same number for the weapon in his hand.
    let weapon: Int?
    let paperMaps: [Int]
    let paperMap: Int
    let isFlashlightOn, isRadioOn: Bool
    /// `mapEnemyStates` by the names of the maps.
    let enemies: [String: UInt32]
    /// Older saves have none.
    let playthrough: Playthrough?

    init(_ save: StorySave, in map: MapName, at place: Int) {
        self.map = map.id
        self.place = place
        count = save.saveCount
        seconds = save.playTime
        flags = save.flags.sorted()
        x = save.position.x
        z = save.position.y
        yaw = save.yaw
        health = save.condition.health
        healing = save.condition.healing
        items = save.belongings.inventory(with: save.condition)
        weapon = save.condition.weaponInHand.flatMap { StoryItem($0)?.rawValue }
        paperMaps = save.belongings.paperMaps.sorted()
        paperMap = save.belongings.paperMap
        isFlashlightOn = save.condition.isFlashlightOn
        isRadioOn = save.belongings.isRadioOn
        enemies = Dictionary(uniqueKeysWithValues: save.livingEnemies.map { ($0.key.id, $0.value) })
        playthrough = save.playthrough
    }

    /// Whether this is where a new game begins after a finished one.
    var isNextGame: Bool { place == Self.nextFear }
    /// `isNextFearMode`: whether this belongs to a game after a finished one.
    package var isNextFear: Bool { playthrough?.isNextFear ?? isNextGame }

    /// Nil for a map that this version does not know.
    package var location: Location? { MapName.all.first { $0.id == map }.map { Location($0) } }

    /// What the map starts with.
    package var story: StorySave {
        let counts = Dictionary(uniqueKeysWithValues: items.map { (StoryItem(rawValue: $0), $1) })
        var belongings = Belongings()
        belongings.replace(with: counts)
        paperMaps.forEach { belongings.takePaperMap($0) }
        belongings.paperMap = paperMap
        belongings.isRadioOn = isRadioOn

        var condition = StoryCondition()
        condition.health = health
        condition.healing = healing
        condition.weapons = Weapon.allCases.filter { StoryItem($0).map { counts[$0] != nil } == true }
        condition.weaponInHand = weapon.flatMap { StoryItem(rawValue: $0).weapon }
        condition.ammunition.keep(counts)
        condition.isFlashlightOn = isFlashlightOn

        var save = StorySave(
            flags: Set(flags), position: [x, z], yaw: yaw, belongings: belongings, condition: condition)
        for map in MapName.all { save.livingEnemies[map] = enemies[map.id] }
        save.saveCount = count
        save.playTime = seconds
        save.playthrough = playthrough ?? Playthrough()
        return save
    }
}
