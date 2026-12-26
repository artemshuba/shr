/// What the game and the functions of a map tell each other for one picture.
package struct ProgramState: Sendable, Equatable {
    package enum Key: Sendable, CaseIterable { case accept, cancel, skip, up, down, left, right }

    /// `g_Screen_FadeStatus`
    package enum Fade: Int, Sendable {
        case clear = 1, covers = 3, black = 5, reveals = 7
    }

    /// `e_CutsceneBorderState`: the black bars above and below a scene.
    package enum Bars: Int, Sendable {
        case hidden = 1, appear = 19, shown = 21, leave = 23
    }

    package var situation: MapSituation
    /// `mapEnemyStates`: one bit for each enemy that has not died for good, for all maps. A map may keep notes of its
    /// own in the place of another one.
    package var enemies: [UInt32]
    /// Metres above the ground plane.
    package var height: Float
    /// Q12, with Y down: the floor below Harry in play. Nil where there is none.
    package var lastFloor: Int?
    /// Harry's direction on the axes of the original, with 4096 units to a turn.
    package var yaw: Int
    /// Q12.
    package var health: Int
    /// Q12 seconds since the last picture.
    package var elapsed: Int
    /// The time that has passed for the world. A function stops it with a zero.
    package var worldTime: Int
    package var isStanding = true
    /// Whether Harry went backward when he last fell from an edge.
    package var hasFallenBackward = false
    /// What went down since the last picture.
    package var keys = Set<Key>()
    /// What is still down, and what a key that stays down repeats with this picture.
    package var heldKeys = Set<Key>(), repeatedKeys = Set<Key>()
    /// The way of the left stick from -64 to 64, to the right and down.
    package var stick = SIMD2<Int>.zero
    package var view = ProgramView()
    package var viewButton = ViewButton()
    /// The bones of Harry that a scene may ask for, by `e_HarryBone`.
    package var bones = [Int: BonePlace]()
    /// The bones of those whom a scene has loaded, by `e_CharaId`: ``MapProgram/loadedCharacters``.
    package var actorBones = [Int: [BonePlace]]()
    /// The bones of Dahlia in the last room, which burn: `g_NpcBoneCoords`.
    package var victimBones = [BonePlace]()
    /// The bone of the last boss that the light around it follows: `npcBoneCoordBuffer[1]`.
    package var bossChest: BonePlace?
    package var fade = Fade.clear
    /// Whether ``fade`` is one to white instead of black.
    package var isFadeWhite = false
    /// Whether ``fade`` starts over, whatever the picture looks like now.
    package var restartsFade = false
    /// Q12 shares of the picture in a second, or zero for the usual speed. Only the functions change it.
    package internal(set) var fadeSpeed = 0
    /// The speed that the update of the map gives to the fade that goes on, in shares like ``fadeSpeed``.
    package internal(set) var changedFadeSpeed: Int?
    package var bars = Bars.hidden
    /// How far the light has gone over to that of ``ProgramRequest/lightChange(_:)``, from 0 to 1.
    package var lightShare: Float?
    /// What the world has now, for the shapes that a function lights with it.
    package var light: LightEnvironment?
    /// The health of the enemies around Harry, Q12.
    package var healthAround = [Int]()
    /// Cybil during the fight on the merry-go-round, who is the only one of ``healthAround`` then.
    package var rider: CarouselRider?
    /// Whether the functions keep new enemies away.
    package var bansEnemies = false
    package var isHarryVisible = true
    /// BgmStatusFlag_Pause: whether a function keeps the world out of this picture without a call that does.
    package internal(set) var isWorldHidden = false
    /// Whether a scene moves Harry. It also keeps him at ``height`` then, wherever the floor is.
    package var isHarryDirected = false
    /// The endings that the player has seen in other games, by their bits in `e_GameEndingFlags`.
    package var seenEndings = 0
    /// The ending that the player has seen, as a bit of `e_GameEndingFlags`. The game is over then.
    package internal(set) var ending: Int?
    /// Whether the scene has ended with Harry's death.
    package internal(set) var isGameOver = false

    package init(
        _ situation: MapSituation, enemies: [UInt32], height: Float = 0, yaw: Int = 0,
        health: Int = 100 << 12, elapsed: Int = 0
    ) {
        self.situation = situation
        self.enemies = enemies
        self.height = height
        self.yaw = yaw
        self.health = health
        self.elapsed = elapsed
        worldTime = elapsed
    }
}
