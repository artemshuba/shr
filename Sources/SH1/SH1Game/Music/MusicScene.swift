import SHCore

/// Everything that the music of a map listens to.
struct MusicScene: Sendable {
    /// `g_GameWork.gameState`, as far as a song tells the screens apart.
    enum Screen: Sendable, Equatable {
        case game
        case inventory(isClosing: Bool)
        /// The way between the game and the inventory.
        case status
        case save(isFadingOut: Bool)
    }

    /// The enemies at the head of the list, where a map puts its boss.
    struct Boss: Sendable {
        /// Q12 for the first of them, with Y down.
        var health = 0, height = 0
        /// `SplitHeadFlag_4` of the first.
        var isOpen = false
        /// `CharaFlag_Hit` of the third.
        var isHit = false
    }

    /// The event flags. Some maps note there where the music has got to.
    var flags: Set<Int>
    /// The number of the current song.
    var song: Int
    /// `mapRoomIdx`
    var room = 0
    /// Where Harry stands on the axes of the disc, in Q12 with Y down.
    var position = SIMD3<Int>.zero
    /// `WorldEnv_IsFlashlightAllowed`, which holds in the dark.
    var allowsFlashlight = false
    var boss = Boss()
    /// `InvItemId_ExaminationRoomKey`
    var hasExaminationRoomKey = false
    var screen = Screen.game
    /// Whether the last screen was the one that saves.
    var comesFromSaving = false
    /// Whether the song is on, `Sd_MidiChannelTaskGet`.
    var isSounding = false
    /// Q12 for each layer.
    var volumes = [Int](repeating: 0, count: 8)
    /// The length of the frame in Q12 seconds. Events hold `elapsed` at zero.
    var raw = 0, elapsed = 0
    var holdsTime = false
    /// Harry has no health left.
    var isDead = false
    /// The inventory, the map or the options are open.
    var isInMenu = false
    /// The radio is on and something is near.
    var hasRadioNoise = false

    init(flags: Set<Int>, song: Int) {
        self.flags = flags
        self.song = song
    }

    func has(_ flag: Int) -> Bool { flags.contains(flag) }

    /// Combat Test knows neither the rooms of a map nor the scene before the fight in MAP4_S03, which sets the flag.
    mutating func enterWormFight() {
        room = OtherShoppingMusic.wormHall
        flags.insert(OtherShoppingMusic.wormAwake)
    }

    /// The same for the roof of MAP4_S05, where another part of the song plays on the ledge.
    mutating func enterMothFight(harry: SIMD3<Int>) {
        room = OtherShoppingMusic.mothRoof
        position = harry
        flags.insert(OtherShoppingMusic.mothAwake)
    }

    /// The same for the merry-go-round of MAP6_S04, where Cybil has come at Harry.
    mutating func enterCarouselFight() {
        flags.formUnion([AmusementParkMusic.carouselOpen, AmusementParkMusic.cybilAwake])
    }

    /// The same for the last room in MAP7_S03, where the boss has come out.
    mutating func enterLastFight(with opponents: CombatOpponents?) {
        flags.insert(FinaleMusic.fightBegun)
        if opponents == .incubus { flags.insert(FinaleMusic.kaufmannHasVial) }
    }
}
