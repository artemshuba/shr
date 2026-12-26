import SH1Assets

extension StorySave {
    /// Demo_DemoFileSavegameUpdate: the save that a demo begins with.
    package init(_ demo: DemoRecording) {
        let story = demo.story
        let items = Dictionary(uniqueKeysWithValues: demo.inventory.map { (StoryItem(rawValue: $0.key.id), $0.value) })
        let place = CombatSpace.world([demo.xQ12, 0, demo.zQ12])
        var belongings = Belongings(items, paperMaps: story.paperMaps, paperMap: story.paperMap)
        belongings.isRadioOn = story.isRadioOn
        var condition = StoryCondition(
            items, weapon: StoryItem(rawValue: demo.equippedItem.id), health: demo.healthQ12)
        condition.isFlashlightOn = story.isFlashlightOn

        self.init(
            flags: story.flags, position: [place.x, place.z], yaw: Float(demo.heading) * .pi / 2048,
            belongings: belongings, condition: condition)
        livingEnemies = Dictionary(uniqueKeysWithValues: zip(MapName.all, story.livingEnemies))
        playthrough.difficulty = CombatDifficulty(rawValue: story.difficulty) ?? .normal
    }
}
