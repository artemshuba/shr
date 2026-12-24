/// The event flags of MAP0_S01.
enum CafeFlag {
    static let knife = 35, flashlight = 36, radio = 37, map = 38
    static let moviePlayed = 39, talkStarted = 40
    /// The Air Screamer flies past the window while Harry looks at the map.
    static let flyByStarted = 41, flyByEnded = 42
    /// Harry has what the door waits for.
    static let hasKnifeAndMap = 43
    static let attackStarted = 45, windowBroke = 46
    /// The scene of the attack is over.
    static let fightBegan = 47
    static let birdDied = 48
    /// Set when Cybil has left. The death of the Air Screamer clears it, as ``fights``.
    static let talkEnded = 49
    static let fights = 50
    static let aftermathPlayed = 51
    /// The radio is on.
    static let radioNoise = 52
    static let nearDrink = 596, farDrink = 597
}
