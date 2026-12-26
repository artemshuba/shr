/// What the merry-go-round of MAP6_S04 looks at while SHR runs the fight with Cybil: `s_PropsMonsterCybil`.
package struct CarouselRider: Sendable, Equatable {
    /// Whether she has no pistol any more, so that it turns fast. `controlState`
    package let isRacing: Bool
    /// Whether she sits on a horse. `field_EC`
    package let rides: Bool
    /// The number of the horse. `field_FE`
    package let horse: Int

    package init(isRacing: Bool, rides: Bool, horse: Int) {
        self.isRacing = isRacing
        self.rides = rides
        self.horse = horse
    }
}
