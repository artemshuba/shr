import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The café from the moment that Cybil has left.
private struct Cafe {
    var world: World
    var cues = [StorySounds.Cue]()
    var voices = [Int]()
    var lines = [String]()

    init(difficulty: CombatDifficulty = .normal) throws {
        world = World(
            map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            difficulty: difficulty)
        world.finishForExploration()
        run(2)
    }

    /// Goes on from a save.
    init(_ save: SaveRecord) throws {
        world = World(
            map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: save.story)
    }

    /// Harry dies in the middle of the fight.
    mutating func loseFight() throws {
        try reachAttack()
        world.finishForExploration()
        run(3)
        world.encounter?.scene.injury.contact(4096 * 500, from: 0)
    }

    mutating func run(_ seconds: Double, controls: Set<Control> = []) {
        for _ in 0..<Int(seconds * 120) { tick(controls) }
    }

    /// Goes on until the condition holds. Returns the seconds that it has taken.
    @discardableResult
    mutating func run(atMost seconds: Double, until isDone: (World) -> Bool) -> Double {
        for tick in 0..<Int(seconds * 120) {
            if isDone(world) { return Double(tick) / 120 }
            self.tick([])
        }
        Issue.record("Nothing has happened in \(seconds) s.")
        return seconds
    }

    mutating func tick(_ controls: Set<Control>) {
        world.advance(seconds: 1 / 120, controls: controls, running: false)
        cues += world.sceneSounds.map(\.cue)
        if let voice = world.voiceCue { voices.append(voice) }
        if let line = world.subtitle, lines.last != line { lines.append(line) }
    }

    /// Presses the button where it finds the row.
    mutating func use(_ row: Int) throws {
        try approach(row)
        press()
        let active = world.activeEvent?.row
        #expect(active == row, "Row \(row)")
    }

    /// The first tick finds the row, and the second one starts it.
    mutating func press() {
        world.interact()
        tick([])
        tick([])
    }

    var radioLevels: [[Int]] { world.radio.map { [$0.mix.left, $0.mix.right] } }

    /// Puts Harry where the button finds the row. Things lie so close together on the counter that the first row of the
    /// table wins from most places.
    mutating func approach(_ row: Int) throws {
        let trigger = try #require(world.map.events.first { $0.row == row }?.trigger)
        let center: SIMD2<Float>
        var way: Float = 0
        switch trigger {
        case .near(let point): center = point
        case .facing(let point, _, _):
            center = point
            way = try #require(trigger.normal).yaw
        default: throw FormatError("Row \(row) has no place.")
        }
        guard stand(at: center, facing: way, for: row) else { throw FormatError("Row \(row) is out of reach.") }
    }

    private mutating func stand(at center: SIMD2<Float>, facing way: Float, for row: Int) -> Bool {
        for step in 0..<24 {
            let yaw = way + Float(step) * .pi / 12
            for distance: Float in [0.3, 0.5, 0.65, 0] {
                let place = center - .forward(yaw) * distance
                guard world.events.next(at: place, yaw: yaw, action: true)?.row == row else { continue }

                world.player.place(at: place, facing: yaw, collision: world.collision)
                if world.events.next(at: world.player.groundPosition, yaw: yaw, action: true)?.row == row {
                    return true
                }
            }
        }
        return false
    }

    /// Waits for the answers of a question and gives one.
    mutating func answer(_ accepts: Bool) {
        run(atMost: 10) { $0.choice != nil }
        if accepts { world.interact() } else { world.decline() }
        run(atMost: 5) { $0.activeEvent == nil }
    }

    /// A remark is on the screen, and the button ends it.
    mutating func readRemark(_ row: Int) throws {
        try use(row)
        let count = lines.count
        run(atMost: 2) { $0.subtitle != nil }
        #expect(lines.count >= count)
        world.finishForExploration()
        run(0.1)
        let isOver = world.activeEvent == nil
        #expect(isOver)
    }

    /// The flashlight lies on the map.
    mutating func takeMap() throws {
        try use(11)
        answer(true)
        try use(12)
        answer(true)
    }

    /// Through the knife, the map and the flight of the bird, up to the attack.
    mutating func reachAttack() throws {
        try use(10)
        answer(true)
        try takeMap()
        run(9)
        try use(4)
    }

    /// A copy first. The test library would describe the whole world for a requirement that fails on it.
    func livingBird() throws -> AirScreamer {
        let bird = bird
        return try #require(bird)
    }

    var bird: AirScreamer? { world.combat?.enemies.lazy.compactMap { $0 as? AirScreamer }.first }
}

@Test(.needsDisc)
func harryLeavesTheTalkWithAPistolInHisPocket() throws {
    let cafe = try Cafe()
    let combat = try #require(cafe.world.combat)
    #expect(!combat.isArmed && combat.carried == [.handgun] && combat.enemies.isEmpty)
    #expect(combat.arms.ammunition[.handgun] == .init(loaded: 15, reserve: 0) && !combat.arms.ammunition.unlimited)
    #expect(cafe.world.combatStatus == nil && cafe.world.canFight)
    #expect(cafe.world.parts == [.window, .knife, .flashlight, .map, .radio, .nearDrink, .farDrink])
}

@Test(.needsDisc)
func harryDrawsHisPistolAndPutsItAway() throws {
    var cafe = try Cafe()
    cafe.world.combatKey(.select(.knife), down: true)
    cafe.run(0.1)
    #expect(cafe.world.combat?.isArmed == false)

    cafe.world.cycleWeapon(by: 1)
    cafe.run(0.1)
    #expect(cafe.world.combat?.isArmed == true && cafe.world.combat?.weapon == .handgun)
    cafe.world.combatKey(.aim, down: true)
    cafe.world.combatKey(.attack, down: true)
    cafe.run(3)
    cafe.world.stopCombatInput()
    let left = try #require(cafe.world.combat?.arms.ammunition[.handgun].loaded)
    #expect(left < 15)
    cafe.run(2)
    cafe.world.combatKey(.select(.handgun), down: true)
    cafe.run(0.1)
    #expect(cafe.world.combat?.isArmed == false && cafe.world.combat?.arms.ammunition[.handgun].loaded == left)
}

@Test(
    .needsDisc,
    arguments: [
        (10, 35, StoryItem.knife), (11, 36, .flashlight), (0, 596, .healthDrink), (1, 597, .healthDrink),
    ])
func thingsAreTakenOrLeft(row: Int, flag: Int, item: StoryItem) throws {
    var cafe = try Cafe()
    try cafe.use(row)
    let growth = cafe.run(atMost: 2) { $0.closeUp?.scale == 1 }
    #expect(abs(growth - 0.25) < 0.05 && cafe.world.closeUp?.item == item && cafe.world.events.flags.contains(flag))
    cafe.answer(false)
    #expect(!cafe.world.events.flags.contains(flag) && cafe.world.closeUp == nil && cafe.cues == [.declines])

    cafe.cues = []
    try cafe.use(row)
    cafe.run(atMost: 10) { $0.choice != nil }
    #expect(cafe.world.choice?.selection == 0 && cafe.world.subtitleColors.count == cafe.world.subtitle?.utf8.count)
    // One press moves once, however long it is.
    cafe.run(0.2, controls: [.backward])
    #expect(cafe.world.choice?.selection == 1 && cafe.cues == [.choice])
    cafe.run(0.2, controls: [.forward])
    cafe.answer(true)
    #expect(cafe.cues == [.choice, .choice, .accepts] && cafe.world.events.flags.contains(flag))
    let belongings = cafe.world.belongings
    switch item {
    case .knife: #expect(cafe.world.combat?.carried == [.handgun, .knife])
    case .flashlight: #expect(belongings.hasFlashlight)
    default: #expect(belongings.healthDrinks == 1)
    }
}

@Test(.needsDisc)
func mapShowsTheBirdBehindTheWindow() throws {
    var cafe = try Cafe()
    try cafe.use(11)
    cafe.answer(true)
    try cafe.use(12)
    cafe.run(atMost: 5) { $0.showsPaperMap }
    cafe.answer(false)
    #expect(!cafe.world.events.flags.contains(38) && cafe.world.windowShot == nil && cafe.bird == nil)
    #expect(cafe.world.blackOpacity < 1)

    cafe.run(1)
    try cafe.use(12)
    cafe.answer(true)
    #expect(cafe.world.events.flags.contains(38) && cafe.world.windowShot?.projection == 263)
    #expect(cafe.world.belongings.hasTownMap && !cafe.world.parts.contains(.map))
    #expect(simd_distance(cafe.world.player.groundPosition, CafeStory.mapPlace) < 0.001)
    let camera = cafe.world.camera

    // Nothing happens for seven and a half seconds, and then the bird passes.
    let wait = cafe.run(atMost: 10) { $0.events.flags.contains(41) }
    #expect((6...7.6).contains(wait) && simd_distance(cafe.world.camera.position, camera.position) < 0.001)
    let start = try cafe.livingBird().position
    let flight = cafe.run(atMost: 6) { $0.events.flags.contains(42) }
    #expect((0.5...3).contains(flight) && cafe.world.windowShot == nil)
    let end = try cafe.livingBird().positionQ12
    #expect(end.y == -10 * 4096 && end.z == 280 * 4096 && simd_distance(start, [0, 10, -280]) > 3)
    cafe.run(0.1)
    #expect(simd_distance(cafe.world.camera.position, camera.position) > 0.5)
    #expect(cafe.world.combat?.sounds.isEmpty == true)
}

@Test(.needsDisc)
func doorWaitsForTheKnifeAndTheMap() throws {
    var cafe = try Cafe()
    // The message of the door, as long as Harry has too little with him.
    try cafe.use(9)
    cafe.world.finishForExploration()
    try cafe.use(10)
    cafe.answer(true)
    cafe.run(0.1)
    #expect(!cafe.world.events.flags.contains(43))
    try cafe.takeMap()
    cafe.run(0.1)
    #expect(cafe.world.events.flags.contains(43))
}

// The levels of the radio are those that PAL SLES-01514 gives to SpuSetVoiceAttr at the same places, in 1/128.
@Test(.needsDisc)
func birdBreaksIn() throws {
    var cafe = try Cafe()
    try cafe.reachAttack()
    let place = cafe.world.player.groundPosition
    #expect(cafe.world.autosave?.story.flags.contains(CafeFlag.fights) == false)
    cafe.voices = []
    cafe.cues = []
    cafe.run(0.5)
    #expect(cafe.world.isFramed && cafe.world.borderOpacity == 1)
    #expect(cafe.world.radio.map(\.cue) == [.radioInterference, .radioStatic])
    #expect(cafe.radioLevels == [[18, 17], [31, 30]])
    #expect(cafe.world.events.flags.isSuperset(of: [50, 52]) && !cafe.world.events.flags.contains(45))

    cafe.run(atMost: 40) { $0.events.flags.contains(45) }
    #expect(cafe.world.parts.contains(.windowOutside) && cafe.voices == [44, 45])
    cafe.run(atMost: 20) { $0.events.flags.contains(46) }
    cafe.tick([])
    #expect(cafe.world.parts.contains(.window) && cafe.radioLevels == [[23, 22], [39, 37]])
    cafe.run(atMost: 10) { !$0.shards.isEmpty }
    #expect(cafe.world.shards.count > 60)
    cafe.run(atMost: 20) { $0.activeEvent == nil }
    #expect(cafe.cues == [.crack, .glass, .shards] && cafe.world.events.flags.contains(47))
    #expect(cafe.world.parts.contains(.brokenWindow) && cafe.world.shards.count > 100)

    // He falls on his back, gasps and gets up again.
    #expect(cafe.world.combat?.reacting == true && cafe.world.combat?.injury.hp == 100)
    let start = cafe.world.player.groundPosition, yaw = cafe.world.player.yaw
    var gasps = 0
    for _ in 0..<(120 * 4) where cafe.world.combat?.reacting == true {
        cafe.tick([.forward])
        gasps += cafe.world.combat?.sounds.filter { $0.sample == .cue(.gasp) }.count ?? 0
    }
    let way = cafe.world.player.groundPosition - start
    #expect(gasps == 1 && cafe.world.combat?.reacting == false && simd_dot(way, .forward(yaw)) < -0.3)
    #expect(cafe.bird?.healthQ12 ?? 0 > 0 && simd_distance(place, start) < 6)
    #expect(cafe.world.musicMix?.song == 1)
}

@Test(.needsDisc)
func textStopsTheFight() throws {
    var cafe = try Cafe()
    try cafe.reachAttack()
    cafe.world.finishForExploration()
    cafe.run(3)
    try cafe.use(1)
    let bird = try cafe.livingBird()
    cafe.run(3)
    #expect(cafe.bird?.positionQ12 == bird.positionQ12 && cafe.world.closeUp != nil)
    cafe.answer(true)
    cafe.run(2)
    #expect(cafe.bird?.positionQ12 != bird.positionQ12)
}

// Player_IsBusy and SysState_ReadMessage_Update with a living enemy: Harry keeps the very pose of the press.
@Test(.needsDisc)
func remarkHoldsHarryWhileTheBirdLives() throws {
    var cafe = try Cafe()
    try cafe.reachAttack()
    cafe.world.finishForExploration()
    cafe.run(3)
    try cafe.approach(8)

    cafe.world.cycleWeapon(by: 1)
    cafe.run(0.1)

    // A raised pistol answers no button. Once it goes down, the arms are still on their way.
    cafe.world.combatKey(.aim, down: true)
    cafe.run(0.6)
    cafe.press()
    #expect(cafe.world.activeEvent == nil)
    try cafe.approach(8)
    cafe.world.combatKey(.aim, down: false)
    cafe.run(0.1)
    cafe.press()
    #expect(cafe.world.activeEvent?.row == 8)

    let bird = try cafe.livingBird(), harry = cafe.world.player.sample, time = cafe.world.sceneTime
    let torso = cafe.world.combat?.torsoPose
    #expect(torso != nil)
    for _ in 0..<240 {
        cafe.tick([.forward])
        let shown = cafe.world.presentation.player?.sample
        #expect(shown == harry && cafe.world.combat?.torsoPose == torso)
    }
    #expect(cafe.bird?.positionQ12 == bird.positionQ12 && cafe.world.sceneTime == time)

    // His arms sink while he settles, and then he fights on.
    cafe.world.interact()
    cafe.tick([])
    cafe.run(atMost: 1) { $0.activeEvent == nil }
    #expect(cafe.world.player.fadingTorso == torso && cafe.world.combat?.torsoPose == nil)
    cafe.run(1)
    #expect(cafe.bird?.positionQ12 != bird.positionQ12)
    let idle = cafe.world.player.sample.frame
    #expect(HeroStance.frames.contains(idle))
}

@Test(.needsDisc)
func harryStandsAtTheDoorAfterTheFight() throws {
    var cafe = try Cafe()
    try cafe.reachAttack()
    cafe.world.finishForExploration()
    cafe.run(3)
    cafe.world.encounter?.scene.direct(AirScreamer.self) {
        $0.take(EnemyDamage(amountQ12: 4096 * 5000, attack: 40, heading: 0, impulse: .zero))
    }
    cafe.run(atMost: 40) { $0.events.flags.contains(51) }
    cafe.run(1)

    // Nothing of the attack is left in his pose. With no enemy alive he breathes on under the text.
    try cafe.use(7)
    cafe.run(0.3)
    #expect(cafe.world.subtitle != nil)
    let first = cafe.world.presentation.player?.sample, isStaged = cafe.world.player.isStaged
    #expect(HeroStance.frames.contains(first?.frame ?? 0) && !isStaged)
    cafe.run(1)
    let second = cafe.world.presentation.player?.sample
    #expect(HeroStance.frames.contains(second?.frame ?? 0) && second != first)
}

@Test(.needsDisc)
func harrySpeaksOverTheBird() throws {
    var cafe = try Cafe()
    try cafe.reachAttack()
    cafe.world.finishForExploration()
    cafe.run(3)
    cafe.voices = []
    cafe.world.encounter?.scene.direct(AirScreamer.self) {
        $0.take(EnemyDamage(amountQ12: 4096 * 5000, attack: 40, heading: 0, impulse: .zero))
    }
    cafe.run(atMost: 40) { $0.events.flags.contains(48) }
    #expect(cafe.world.events.flags.isDisjoint(with: [49, 50]))
    cafe.run(atMost: 20) { $0.events.flags.contains(51) }
    #expect(cafe.voices == [46] && cafe.world.radio.isEmpty && !cafe.world.events.flags.contains(52))

    // The radio is his now, and it opens the door to the town.
    try cafe.use(13)
    cafe.answer(true)
    #expect(cafe.world.belongings.hasRadio && !cafe.world.parts.contains(.radio))
    cafe.cues = []
    try cafe.use(6)
    cafe.run(atMost: 3) { $0.nextLocation != nil }
    #expect(cafe.world.nextLocation == .town && cafe.cues == [.doorOpens] && cafe.world.blackOpacity == 1)

    let departure = cafe.world.departure
    let save = try #require(departure)
    var town = World(
        map: try TestDisc.map(.town), combatAssets: try TestDisc.combatAssets(), isPractice: false, arrival: save)
    town.fadeIn()
    #expect(simd_distance(town.player.groundPosition, [21.8, -56.5]) < 0.1)
    #expect(town.combat?.carried == [.handgun, .knife])
    town.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(town.sceneSounds.map(\.cue) == [.doorCloses])
    for _ in 0..<120 { town.advance(seconds: 1 / 120, controls: [.forward], running: false) }
    #expect(town.sceneSounds.isEmpty && town.blackOpacity == 0)
}

/// The game ends with a hint, and CONTINUE of the main menu begins with the attack again.
@Test(.needsDisc)
func deathGoesBackToTheAutosave() throws {
    var cafe = try Cafe()
    try cafe.loseFight()
    let autosave = cafe.world.autosave
    let save = try #require(autosave)
    let fall = cafe.run(atMost: 15) { $0.gameOver != nil }
    #expect(fall > 2 && cafe.world.inCutscene && cafe.world.gameOverPicture == nil)

    let words = cafe.run(atMost: 5) { $0.gameOverPicture == .words }
    cafe.run(0.1)
    #expect((1.9...2.3).contains(words) && cafe.world.musicMix == nil)
    let tip = cafe.run(atMost: 10) { if case .tip = $0.gameOverPicture { true } else { false } }
    #expect((4.4...5).contains(tip) && cafe.world.radio.isEmpty && cafe.world.seenTips.count == 1)
    cafe.run(1)
    cafe.world.interact()
    let end = cafe.run(atMost: 3) { $0.end == .death }
    #expect((0.4...0.8).contains(end) && cafe.world.blackOpacity == 1)
    // Only the count of the returns has changed.
    var counted = save
    counted.countReturn()
    #expect(cafe.world.autosave == counted && counted != save && save.location == .cafe)

    var again = try Cafe(save)
    #expect(again.world.gameOver == nil && again.world.events.flags == save.story.flags)
    #expect(simd_distance(again.world.player.groundPosition, save.story.position) < 0.01)
    #expect(again.world.combat?.injury.hp == 100 && again.world.combat?.carried == [.handgun, .knife])
    #expect(again.bird?.gliding == true && again.world.parts.contains(.window))
    again.run(1)
    #expect(again.world.blackOpacity == 0 && again.world.activeEvent == nil)

    // The attack comes again.
    again.world.interact()
    again.run(0.1)
    #expect(again.world.activeEvent?.row == 4)
}

/// Hard has no hints. The words are the end.
@Test(.needsDisc)
func deathOnHardGivesNoHint() throws {
    var cafe = try Cafe(difficulty: .hard)
    try cafe.loseFight()
    #expect(cafe.world.combat?.arms.rules.difficulty == .hard)
    #expect(cafe.world.autosave?.story.playthrough.difficulty == .hard)
    cafe.run(atMost: 25) { $0.gameOverPicture == .words }
    let end = cafe.run(atMost: 10) { $0.end == .death }
    #expect((4.4...5).contains(end) && cafe.world.gameOverPicture == .words && cafe.world.seenTips.isEmpty)
}

@Test
func hintsComeUpOnceEach() {
    var seen = Set<Int>(), random = CombatRandom()
    for count in 1...15 {
        _ = GameOverScene(seen: &seen, usesFlashlight: true, hasTip: true, random: &random)
        #expect(seen.count == count)
    }
    _ = GameOverScene(seen: &seen, usesFlashlight: true, hasTip: true, random: &random)
    #expect(seen.count == 1)
}

@Test
func glassFallsToTheFloor() {
    var glass = GlassShards(), random = CombatRandom()
    glass.smash(.first, random: &random)
    let first = glass.shown.count
    glass.smash(.second, random: &random)
    #expect(first > 60 && glass.shown.count > first && glass.shown.count <= 300)
    #expect(glass.shown.allSatisfy { $0.corners.count == 4 && $0.cell.max() < 4 && $0.cell.min() >= 0 })

    for _ in 0..<(120 * 4) { glass.advance(raw: 34, random: &random) }
    #expect(glass.isEmpty)
}

/// Rows 7 to 9, 14 to 16 and 18 to 21, after the talk, in the fight and after it.
@Test(.needsDisc)
func thingsAroundTheCafeHaveRemarks() throws {
    var cafe = try Cafe()
    for row in [9, 15, 18, 19, 20, 21] { try cafe.readRemark(row) }
    try cafe.reachAttack()
    cafe.world.finishForExploration()
    cafe.run(0.5)
    for row in [8, 14, 16] {
        // Nobody reads while he lies on the floor.
        cafe.run(atMost: 10) { $0.combat?.reacting == false }
        try cafe.readRemark(row)
    }
    #expect(Set(cafe.lines).count >= 7)
}

// The answers of PAL SLES-01514 on the line z = 266.5 before the pinball machine, which is the edge of its reach.
// Places are quarters of a metre and directions sixteenths of a turn from the original's +Z towards +X.
@Test(.needsDisc)
func edgeOfTheReachMatchesTheOriginal() throws {
    let expected = [12: 4...4, 13: 4...4, 14: 4...12, 15: 4...12, 16: 12...12, 17: 12...12]
    let cafe = try Cafe()
    for x in 0...28 {
        let found = (0..<16).filter { direction in
            let yaw = Float(direction) * .pi / 8
            return cafe.world.events.next(at: [Float(x) / 4, -266.5], yaw: yaw, action: true)?.row == 18
        }
        #expect(found == expected[x].map { Array($0) } ?? [], "\(x)")
    }
}

/// The list of saves opens over the notebook, and the rest of the café goes on after it.
@Test(.needsDisc)
func notebookOpensTheSaves() throws {
    var cafe = try Cafe()
    let point = try #require(cafe.world.map.events.first { if case .save = $0.target { true } else { false } })
    guard case .facing(let center, _, _) = point.trigger, let normal = point.trigger.normal else {
        throw FormatError("The notebook has moved.")
    }

    cafe.world.player.place(at: center - normal * 0.4, facing: normal.yaw, collision: cafe.world.collision)
    cafe.world.interact()
    for _ in 0..<10 where cafe.world.saveScreen == nil {
        cafe.world.menuKey(.enter, down: true)
        cafe.run(0.1)
        cafe.world.menuKey(.enter, down: false)
        cafe.run(0.5)
    }
    #expect(cafe.world.saveScreen != nil)

    cafe.world.menuKey(.cancel, down: true)
    cafe.run(1)
    cafe.world.menuKey(.cancel, down: false)
    cafe.run(0.5)
    #expect(!cafe.world.inCutscene)
    try cafe.use(10)
}
