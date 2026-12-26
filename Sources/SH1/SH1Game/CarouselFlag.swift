/// The event flags of the fight on the merry-go-round of MAP6_S04.
enum CarouselFlag {
    static let isGunPhaseOver = 444, hasDisarmed = 445, isDefeated = 446, isOver = 447
    /// Harry has used the Aglaophotis on her, and the scene of that is over.
    static let isTreated = 448, isRescued = 449
    static let isFree = 450
    /// She rides a horse, or the merry-go-round still turns after that.
    static let rides = 455
    /// The parasite leaves her.
    static let parasiteLeaves = 462
    /// The scene of her death has ended, and its movie before it.
    static let hasEnded = 463, hasShown = 470
}
