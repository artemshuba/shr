import SH1Assets

/// Twinfeeler_ControlUpdate: what the larva is up to, where it is and how fast it goes.
///
/// Speeds are Q12 metres a second, times Q12 seconds, angles 4096 units a turn.
struct TwinfeelerControl: Sendable {
    /// model.controlState. The states of the scenes before and after the fight are left out, and so are two that nothing
    /// starts.
    enum State: Int, Sendable {
        case recoil = 2
        /// Waits under the floor.
        case lurk
        case dig
        /// Comes up near Harry.
        case rise
        /// Comes up in front of Harry and throws acid.
        case spit
        case die = 9
        case crawl
        /// Under the floor for good.
        case gone
    }

    static let fullHealth = 3000 * 4096
    /// What is left of it when it dies.
    private static let lastHealth = 20 * 4096
    /// No health to hit: it is under the floor or dead.
    private static let noHealth = -1
    /// Below any floor, 10 m.
    private static let depth = 10 * 4096

    private static let riseSpeed = 7372, crawlSpeed = 4915, digSpeed = 3636
    /// Twinfeeler_Control_9 slows down by this, metres a second squared.
    private static let brake = 4096
    /// How long it lurks, how long the floor moves before it comes up, after what time under it the health goes, and
    /// how long it lies still before it creeps away to die.
    private static let lurkTime = 8192, riseTime = 2867, coverTime = 4096, stillTime = 20480
    /// It comes up a metre from the point that it picked and looks for the floor and the walls a metre ahead.
    private static let reach = 4096
    /// It throws acid if it looks at Harry within an eighth of a turn.
    private static let aim = 512
    /// The key after which it throws.
    private static let throwKey = 5
    /// The last key of the crawl.
    private static let restKey = 258
    /// It turns to Harry fast until this key and slowly from there on, units a second.
    private static let lateKey = 15, fastTurn = 512, slowTurn = 170
    /// It does not turn for less than this.
    private static let leastTurn = 56
    /// A wall nearer than this ends its way, and the height of the ray that looks for one.
    private static let wallDistance = 8192, wallRay = -1228
    /// How high over Harry's feet the acid goes, a metre.
    private static let chest = 4096
    /// Twinfeeler_FloorSet. A floor above a metre is no floor, and it comes up here then: 118.5 m and 137.9 m.
    private static let highestFloor = -4096, refuge = SIMD2(485_376, 564_838)

    private(set) var state = State.lurk
    var playback: EnemyPlayback<TwinfeelerMotion>
    var position: SIMD3<Int>
    var yaw: Int
    var speed = 0
    /// Q12, or -1 while nothing can hit it.
    private(set) var health = noHealth
    /// TwinfeelerFlag_Underground
    private(set) var isUnderground = true
    /// CharaFlag_Unk2. From the deadly hit on nothing hurts Harry.
    private(set) var isDying = false
    private(set) var events = [TwinfeelerEvent]()
    /// The holes that it has begun to dig since the last look.
    private(set) var digs = [TwinfeelerDig]()
    /// prevHealth, what it has when it comes up again.
    private var hiddenHealth = fullHealth
    /// field_118. The deadly hit met it above the floor, so it falls over at once.
    private var fallsAtOnce = false
    /// The order that the picks of the next hole have left in the table of the map.
    private var neighbors: [Int]
    /// model.stateStep and digTimer.
    private var step = 0, timer = 0
    private var meter = PollMeter()

    init(at p: SIMD3<Int>, yaw: Int, assets: TwinfeelerAssets) {
        position = [p.x, Self.depth, p.z]
        self.yaw = yaw
        neighbors = assets.neighbors
        playback = EnemyPlayback(.crawl, tracks: assets.tracks, key: Self.restKey)
        playback.link(.crawl)
    }

    /// The health that is left, wherever it is.
    var remainingHealth: Int { isDying ? 0 : health >= 0 ? health : hiddenHealth }

    // MARK: - Update order

    /// - Parameter head: Where the last pose has the head, native Q12.
    mutating func act(
        _ view: TwinfeelerView, head: SIMD3<Int>, assets: TwinfeelerAssets, random: inout CombatRandom
    ) {
        meter.advance(view.step)
        events.removeAll(keepingCapacity: true)
        digs.removeAll(keepingCapacity: true)
        run(view, head: head, assets: assets, random: &random)
    }

    /// func_800D5BC8. A state that has just begun gets its first step in the same update, after the body has moved.
    mutating func begin(
        _ view: TwinfeelerView, head: SIMD3<Int>, assets: TwinfeelerAssets, random: inout CombatRandom
    ) {
        if step == 0 { run(view, head: head, assets: assets, random: &random) }
    }

    private mutating func run(
        _ view: TwinfeelerView, head: SIMD3<Int>, assets: TwinfeelerAssets, random: inout CombatRandom
    ) {
        switch state {
        case .recoil: recoil()
        case .lurk: lurk(view, assets: assets, random: &random)
        case .dig: dig(view)
        case .rise: rise(view)
        case .spit: spit(view, head: head)
        case .die: die(view, assets: assets)
        case .crawl: crawl(assets)
        case .gone: leave()
        }
    }

    // MARK: - Damage

    /// func_800D3E58
    mutating func take(_ damage: Int, isHarryDead: Bool, assets: TwinfeelerAssets) {
        let trait = assets.trait(of: playback.motion)
        health = max(health - damage, 0)
        guard health > Self.lastHealth else {
            guard !isHarryDead, state != .die else { return }

            fallsAtOnce = !trait.contains(.rears)
            health = Self.noHealth
            hiddenHealth = Self.noHealth
            isDying = true
            enter(.die)
            return
        }

        if state != .recoil && !trait.contains(.steady) { enter(.recoil) }
    }

    // MARK: - Steps shared by the states

    private var isDone: Bool { playback.motion == .idle && !playback.active }

    private mutating func enter(_ next: State) {
        state = next
        step = 0
    }

    private mutating func submerge() {
        position.y = Self.depth
        isUnderground = true
    }

    private mutating func hideHealth() {
        guard health >= 0 else { return }

        hiddenHealth = health
        health = Self.noHealth
    }

    private func ahead(of point: SIMD3<Int>) -> SIMD2<Int> {
        SIMD2(point.x, point.z) &+ GroanerMovement.offset(Self.reach, along: yaw)
    }

    /// func_800D4924. Whether it leaves the soft floor with the next metre.
    private func reachesEdge(_ assets: TwinfeelerAssets) -> Bool {
        !assets.isSoft(ahead(of: position) &>> 4)
    }

    /// Twinfeeler_FloorSet
    private mutating func surface(_ floor: (SIMD2<Int>) -> Int) {
        let own = SIMD2(position.x, position.z)
        position.y = floor(ahead(of: position))
        if position.y < Self.highestFloor {
            position.y = floor(own)
            if position.y < Self.highestFloor {
                position.x = Self.refuge.x
                position.z = Self.refuge.y
                position.y = floor(own)
            }
        }
        isUnderground = false
    }

    /// func_800D43AC
    private mutating func turn(to harry: SIMD3<Int>, key: Int) {
        let error = GroanerMovement.signed(
            CombatAngles.angle(harry.x - position.x, harry.z - position.z) - yaw)
        guard abs(error) > Self.leastTurn else { return }

        yaw += error.signum() * meter.amount(key < Self.lateKey ? Self.fastTurn : Self.slowTurn)
    }

    // MARK: - States

    /// Twinfeeler_Control_3. It goes where Harry is about to be.
    private mutating func lurk(
        _ view: TwinfeelerView, assets: TwinfeelerAssets, random: inout CombatRandom
    ) {
        if step == 0 {
            timer = Self.lurkTime
            playback.link(.crawl)
            step = 1
        }
        submerge()

        if timer < 0 {
            let harry = view.harry.position
            let cell = TwinfeelerCell.ambush(view.harry, assets: assets, neighbors: &neighbors, random: &random)
            let hole = cell.point(random: &random)
            yaw = CombatAngles.angle(harry.x - hole.x, harry.z - hole.y)
            position.x = hole.x - CombatAngles.sine(yaw)
            position.z = hole.y - CombatAngles.sine(yaw + 1024)

            let error = CombatAngles.angle(harry.x - position.x, harry.z - position.z) - yaw
            enter(abs(GroanerMovement.signed(error)) >= Self.aim ? .rise : .spit)
        }
        timer -= view.step.delta
    }

    /// The first steps of Twinfeeler_Control_5 and 6. The floor moves before it breaks.
    private mutating func breakOut(_ view: TwinfeelerView) {
        if step == 0 {
            timer = Self.riseTime
            digs.append(TwinfeelerDig(way: .up, point: position))
            step = 1
        }
        guard step == 1, timer < 0 else { return }

        health = hiddenHealth
        surface(view.floor)
        speed = Self.riseSpeed
        playback.link(.resurface)
        events.append(.play(.feelerRise))
        step = 2
    }

    /// Twinfeeler_Control_5
    private mutating func rise(_ view: TwinfeelerView) {
        let wasOut = step == 2, key = playback.frame
        breakOut(view)
        if wasOut { turn(to: view.harry.position, key: key) }
        timer -= view.step.delta
        if isDone { enter(.crawl) }
    }

    /// Twinfeeler_Control_6
    private mutating func spit(_ view: TwinfeelerView, head: SIMD3<Int>) {
        let isOut = step >= 2, key = playback.frame
        breakOut(view)
        if isOut {
            if step == 2 && key > Self.throwKey {
                events.append(.play(.feelerAcid))
                events.append(.spit(from: head, to: view.harry.position &- [0, Self.chest, 0]))
                step = 3
            }
            turn(to: view.harry.position, key: key)
        }
        if isDone { enter(.crawl) }
        timer -= view.step.delta
    }

    /// Twinfeeler_Control_10
    private mutating func crawl(_ assets: TwinfeelerAssets) {
        if step == 0 {
            speed = Self.crawlSpeed
            playback.link(.crawl)
            events.append(.play(.feelerCrawl))
            step = 1
        } else if reachesEdge(assets) {
            enter(.dig)
        }
    }

    /// Twinfeeler_Control_4
    private mutating func dig(_ view: TwinfeelerView) {
        if step == 0 {
            digs.append(TwinfeelerDig(way: .down, point: position))
            timer = 0
            events.append(.play(.feelerBurrow))
            playback.link(.burrow)
            speed = Self.digSpeed
            step = 1
        }
        if step == 1 && timer >= Self.coverTime {
            hideHealth()
            step = 2
        }
        if isDone {
            events.append(.stop(.feelerBurrow))
            enter(.lurk)
        }
        timer += view.step.delta
    }

    /// Twinfeeler_Control_2
    private mutating func recoil() {
        if step == 0 {
            playback.link(.recoil)
            step = 1
        }
        if isDone {
            enter(.dig)
            speed = 0
        }
    }

    /// Twinfeeler_Control_9
    private mutating func die(_ view: TwinfeelerView, assets: TwinfeelerAssets) {
        if step == 0 {
            events.append(.stop(.feelerBurrow))
            if fallsAtOnce {
                collapse()
            } else {
                playback.link(.rear)
                step = 1
            }
        }
        advanceDeath(view, assets: assets)

        if step < 5 {
            let change = (view.step.delta * Self.brake) >> 12
            speed = speed > 0 ? max(speed - change, 0) : min(speed + change, 0)
        }
        timer -= view.step.delta
    }

    private mutating func collapse() {
        events.append(.play(.feelerCry))
        playback.link(.collapse)
        step = 2
    }

    private mutating func advanceDeath(_ view: TwinfeelerView, assets: TwinfeelerAssets) {
        switch step {
        case 1 where isDone: collapse()
        case 2 where playback.motion == .still && !playback.active:
            timer = Self.stillTime
            step = 3
        case 3 where timer < 0:
            playback.link(.settle)
            step = 4
        case 4 where isDone:
            speed = Self.crawlSpeed
            playback.link(.crawl)
            step = 5
        case 5:
            let ray = SIMD3(position.x, Self.wallRay, position.z)
            guard reachesEdge(assets) || view.wall(ray, yaw).map({ $0 < Self.wallDistance }) == true else { return }

            digs.append(TwinfeelerDig(way: .down, point: position))
            events.append(.play(.feelerBurrow))
            playback.link(.burrow)
            speed = Self.digSpeed
            step = 6
        case 6 where isDone:
            events.append(.stop(.feelerBurrow))
            enter(.gone)
        default: break
        }
    }

    /// Twinfeeler_ControlIdle
    private mutating func leave() {
        if step == 0 {
            speed = 0
            step = 1
        }
        submerge()
    }
}
