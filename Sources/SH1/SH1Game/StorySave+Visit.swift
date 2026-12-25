import SH1Assets

extension StorySave {
    /// A walk through a map outside the story, with what Harry needs to see and to defend himself.
    ///
    /// - Parameter entry: Where he comes in.
    package init(visiting entry: RoomEntry) {
        var belongings = Belongings()
        belongings.take(.flashlight)
        belongings.take(.radio)

        entry.paperMap.map { belongings.paperMap = $0 }

        var condition = StoryCondition()
        condition.weapons = [.knife, .handgun]
        condition.weaponInHand = .handgun
        condition.isFlashlightOn = true
        condition.ammunition.add(Self.visitingRounds, for: .handgun)

        self.init(
            flags: [], position: entry.position, yaw: entry.yaw, hasDoorCamera: entry.hasDoorCamera,
            belongings: belongings, condition: condition)
    }

    private static let visitingRounds = 60
}
