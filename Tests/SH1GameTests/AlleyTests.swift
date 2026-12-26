import SH1TestSupport
import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// SLES-01514 MAP0_S00, rows at overlay + 0x1615c and points at 0x800e1094,
// read independently of the Swift decoder. Renderer coordinates negate Z.
@Test(.needsDisc)
func alleyRows() throws {
    let track = try #require(try TestDisc.map(.opening).opening)
    let rows = track.events
    try #require(rows.count == 71)

    func entry(_ row: Int) throws -> RoomEntry {
        guard case .room(let entry) = rows[row].target else { throw FormatError("Row \(row) loads no room.") }
        return entry
    }
    let rooms: [(row: Int, complete: Int, position: SIMD2<Float>, yaw: Float)] = [
        (15, 13, [-96.4, -247], .pi / 2), (17, 14, [-270, -255.6], .pi),
        (18, 0, [-190, -224.8], 0), (19, 0, [-270, -255.6], .pi),
    ]
    for room in rooms {
        let entry = try entry(room.row)
        #expect(simd_distance(entry.position, room.position) < 0.001, "Row \(room.row)")
        #expect(abs(entry.yaw - room.yaw) < 0.0001 && rows[room.row].completeFlag == room.complete)
        #expect(rows[room.row].activation == .button)
    }

    #expect(rows[16].target == .message(25) && rows[25].target == .message(27) && rows[28].target == .message(30))
    #expect(rows[20...22].allSatisfy { $0.target == .callback(.lockedDoor) })
    #expect(rows[23].callback == .darkness && rows[23].requiredFlag == 15)
    #expect(rows[24].callback == .deadEnd && rows[24].requiredFlag == 14 && rows[24].completeFlag == 19)
    #expect(rows[27].callback == .nightmare && rows[27].requiredFlag == 16)
    #expect(rows[32].callback == .collapse && rows[32].requiredFlag == 25)
    #expect(rows[33].requiredFlag == 26)
    if case .map(let map, let entry, let sound) = rows[33].target {
        #expect(map == 1 && sound == .silent && simd_distance(entry.position, [2, -271.4]) < 0.01)
    } else {
        Issue.record("Row 33 leads to no map.")
    }

    #expect(track.pages(from: 25) == ["I've got to follow her..."])
    #expect(track.pages(from: 27) == ["A dead end?\nWhat the hell!?"])
    #expect(track.pages(from: 36) == ["The street is blocked.", "Can't get out of town\nthrough here."])
}

@Test func roomChangeHoldsForOneSecond() {
    let point = RoomEntry.fixture
    var change = RoomChange(point)
    #expect(change.isStarting && change.lostLevels == 0)
    let early = change.tick(raw: 4095)
    #expect(!early)
    // One level for every second of 50 vertical blanks, less one Q12 unit of time.
    #expect(!change.isStarting && change.lostLevels == 24)
    let ready = change.tick(raw: 1)
    #expect(ready)
}

@Test func roomRowSetsItsFlagBeforeLoading() {
    let row = MapEvent(
        row: 15, requiredFlag: 0, completeFlag: 13, transitionFlags: 0, target: .room(.fixture), trigger: .tick,
        activation: .automatic)
    var events = EventDispatcher([row])
    _ = events.beginTick(at: .zero, yaw: 0)
    #expect(events.current?.row == 15 && events.flags.isEmpty)
    _ = events.beginTick(at: .zero, yaw: 0)
    #expect(events.flags == [13])
    events.enterRoom()
    #expect(events.current == nil)
}

/// The save of a demo has set flag 0, which stands for no flag in a row.
@Test func rowWithoutAFlagIsNeverDone() {
    let row = MapEvent(
        row: 15, requiredFlag: 0, completeFlag: 0, transitionFlags: 0, target: .room(.fixture), trigger: .tick,
        activation: .automatic)
    var events = EventDispatcher([row], flags: [0])
    _ = events.beginTick(at: .zero, yaw: 0)
    #expect(events.current?.row == 15)
}

@Test(.needsDisc)
func messagesAndLockedDoors() throws {
    let collision = TownCollision(map: try TestDisc.map(.opening))
    var player = TownPlayer(collision: collision)

    var scene = MessageScene([StoryPage("one"), StoryPage("two")])
    var finished = false
    func subtitle(confirm: Bool = false) -> String? {
        finished = scene.tick(raw: 34, confirm: confirm, player: &player, collision: collision)
        return scene.subtitle
    }
    #expect(scene.subtitle == nil)
    // A press during the setup of a page does not skip it.
    #expect(subtitle(confirm: true) == "one")
    #expect(subtitle() == "one")
    // The first press completes the page, the second one turns it.
    #expect(subtitle(confirm: true) == "one")
    #expect(subtitle(confirm: true) == nil)
    #expect(subtitle() == "two" && !finished)
    // A page that has typed itself out needs only one.
    for _ in 0..<10 { _ = subtitle() }
    #expect(subtitle(confirm: true) == nil && finished)

    scene = MessageScene([StoryPage("end")], stopsFirst: true)
    #expect(subtitle() == nil)
    #expect(subtitle() == "end")
    #expect(subtitle(confirm: true) == "end")
    #expect(subtitle(confirm: true) == nil && !finished)
    #expect(subtitle() == nil && finished)

    var door = LockedDoorScene()
    var ticks = [(finished: Bool, rattles: Bool)]()
    for raw in [409, 1, 1] {
        let finished = door.tick(raw: raw, player: &player, collision: collision)
        ticks.append((finished, door.rattles))
    }
    #expect(ticks.map(\.finished) == [false, false, true] && ticks.map(\.rattles) == [true, false, false])
}

// Normal input from the gate through all three rooms. The second visit
// to the first door leads somewhere else, as in the original.
@Test(.needsDisc)
func alleyRoomsConnect() throws {
    var walk = AlleyWalk(World(map: try TestDisc.map(.opening)))
    try walk.meetCheryl()
    try walk.go(to: [[-54, -126], [-62, -110], [-62, -60], [-61, -49], [-57.5, -47]])
    #expect(walk.world.events.flags.isSuperset(of: [4, 7, 8]) && !walk.world.events.flags.contains(13))

    try checkGate(&walk)
    walk.approach([-98, -247])
    walk.use()
    #expect(walk.world.subtitle == "I've got to follow her...")
    walk.closeRemark()
    #expect(!walk.world.inCutscene)

    let toExit: [SIMD2<Float>] = [
        [-92, -245.5], [-91, -238], [-91, -229.2], [-101, -229.1], [-102.5, -227.2], [-109.5, -227], [-110, -224.7],
    ]
    try walk.go(to: toExit)
    #expect(walk.lowest < -0.7)
    #expect(walk.world.musicMix?.layers == [0, 127, 0, 0, 0, 0, 0, 0])
    #expect(abs(walk.world.darknessWeight - 0.5) < 0.01 && walk.world.weather == StreetWeather())
    walk.approach([-110, -223])
    walk.use()
    walk.expectRoom([-270, -255.6], flag: 14)

    #expect(walk.world.events.flags.contains(18) && !walk.world.events.flags.contains(15))
    #expect((0.6...0.75).contains(walk.world.darknessWeight))

    // Past the wheelchair to the courtyard where the nightmare will start.
    let depth: [SIMD2<Float>] = [
        [-267, -252], [-267, -246], [-260, -245], [-259.3, -240], [-259.3, -229.3], [-252.2, -229],
    ]
    try walk.go(to: depth + [[-252, -221]])
    #expect(walk.world.darknessWeight == 1 && walk.world.events.flags.isSuperset(of: [15, 16, 17]))
    // Four boxes on the way each brought in another layer of the music.
    #expect(walk.world.events.flags.isSuperset(of: 20...23))
    #expect(walk.world.musicMix?.layers == [0, 127, 127, 127, 127, 127, 0, 0])
    // The wheel has replaced the sound of the street.
    #expect(walk.world.wheelchair.isPresent && !walk.world.openingAmbience && !walk.world.insects.shown.isEmpty)
    #expect(walk.remarks == ["That's strange,\nit's getting darker.", "......better than nothing,\nI guess."])
    #expect(walk.strikes == 1 && walk.world.visiblePlayer?.carriesLighter == true)
    #expect(walk.world.lighter.isBurning && walk.world.lighter.flame != nil && walk.world.lighter.light > 0.85)
    // Without combat assets the row of the nightmare stays out, so Harry and the doors are free.
    #expect(!walk.world.inCutscene && walk.world.weather.drops > 0)
    #expect(walk.world.raindrops.count > walk.world.weather.drops * 8 / 10)
    try walk.go(to: depth.reversed() + [[-269.9, -255.4]])
    walk.approach([-270, -257])
    walk.use()
    walk.expectRoom([-190, -224.8], flag: 14)
    try walk.go(to: [[-189.5, -226.8], [-187, -227]])
    walk.approach([-184, -227], ticks: 150)
    #expect(walk.world.subtitle == "A dead end?\nWhat the hell!?")
    walk.closeRemark()
    walk.wait(1)
    #expect(!walk.world.inCutscene && walk.world.events.flags.contains(19))
    try walk.go(to: [[-189.5, -226.8], [-190, -224.7]])
    walk.approach([-190, -223])
    walk.use()
    walk.expectRoom([-270, -255.6], flag: 14)

    #expect(walk.world.visiblePlayer?.carriesLighter == true)

    walk.world.reset()
    #expect(!walk.world.lighter.isBurning && walk.world.visiblePlayer?.carriesLighter != true)
    #expect(walk.world.events.flags.isEmpty && walk.world.doorCue == nil)
    #expect(walk.world.darknessWeight == 0 && walk.world.weather == StreetWeather())
}

// Every remark comes from a row of the map's table. Only the light decides whether Harry sees the object.
@Test(.needsDisc)
func alleyObjectsAnswer() throws {
    var walk = AlleyWalk(World(map: try TestDisc.map(.opening)))
    try walk.meetCheryl()
    try walk.go(to: [[-54, -126], [-62, -110], [-62, -60], [-61, -49], [-57.5, -47]])
    walk.approach([-56, -47])
    walk.use()
    walk.expectRoom([-96.4, -247], flag: 13)
    #expect(walk.look(at: [-94.1, -246.6], ticks: 160) == "Jesus!\nWhat is that?")

    try walk.go(to: [
        [-92, -245.5], [-91, -238], [-91, -229.2], [-101, -229.1], [-102.5, -227.2], [-109.5, -227], [-110, -224.7],
    ])
    walk.approach([-110, -223])
    walk.use()
    walk.expectRoom([-270, -255.6], flag: 14)

    // The lighter burns by the time that he reaches the wheelchair.
    try walk.go(to: [[-267, -252], [-267, -247], [-266.6, -245.8]])
    #expect(walk.world.lighter.flame != nil)
    #expect(walk.look(at: [-268, -245.4], ticks: 110) == "A broken wheelchair?\nWhat's this doing here?")

    try walk.go(to: [[-260, -245]])
    #expect(walk.look(at: [-258, -244], ticks: 170) == "What's this?")
    try walk.go(to: [[-259.3, -240], [-259.3, -229.3], [-252.2, -229], [-252, -221], [-251.6, -218]])
    #expect(walk.look(at: [-249.4, -218], ticks: 170) == "What?\nWhat has happened here?")
}

// Follow the load tick by tick: the gate sound, the held picture, then the fade.
private func checkGate(_ walk: inout AlleyWalk) throws {
    walk.approach([-56, -47])
    let before = try #require(walk.world.visiblePlayer).position
    walk.world.interact()
    walk.wait(1)
    #expect(walk.world.activeEvent?.row == 15 && walk.world.doorCue == nil)
    let picture = walk.world.presentation.camera
    walk.wait(1)
    #expect(walk.world.doorCue == .opens && walk.world.events.flags.contains(13))
    walk.wait(60)
    #expect(walk.world.doorCue == nil && walk.world.blackOpacity == 0 && walk.world.lostLevels == 12)
    let held = walk.world.presentation
    #expect(held.player?.position == before && held.camera.position == picture.position)

    walk.expectRoom([-96.4, -247], flag: 13)
    #expect(walk.world.cheryl == nil)
}

struct AlleyWalk {
    /// Fifty metres at a walk.
    private static let longestLeg = 50 * 120

    var world: World
    private(set) var lowest: Float = 0
    /// What Harry says and strikes in the lighter scene.
    private(set) var remarks = [String]()
    private(set) var strikes = 0

    init(_ world: World) {
        self.world = world
    }

    /// The intersection north of the wreck starts the approach, the movie and the sighting.
    mutating func meetCheryl() throws {
        world.finishForExploration()
        face([-4, -140])
        for _ in 0..<2400 where !world.spottedCheryl {
            step([.forward])
            if world.inCutscene { world.finishForExploration() }
        }
        try #require(world.spottedCheryl)
    }

    mutating func wait(_ ticks: Int) {
        for _ in 0..<ticks { step([]) }
    }

    /// Steps up to a door. The action reaches half a metre ahead.
    mutating func approach(_ door: SIMD2<Float>, ticks: Int = 60) {
        face(door)
        for _ in 0..<ticks { step([.forward]) }
        wait(40)
    }

    /// Presses the action button and lets the selected row start.
    mutating func use() {
        world.interact()
        wait(3)
    }

    /// Steps up to an object, asks about it and closes the remark again.
    mutating func look(at object: SIMD2<Float>, ticks: Int = 60) -> String? {
        approach(object, ticks: ticks)
        use()
        let remark = world.subtitle
        // The bars belong to scenes. A remark comes without them.
        #expect(world.borderOpacity == 0 && !world.isFramed)
        guard remark != nil else { return nil }

        closeRemark()
        #expect(!world.inCutscene)
        return remark
    }

    /// One press completes the page, the next one turns it.
    mutating func closeRemark() {
        for _ in 0..<2 {
            world.interact()
            wait(2)
        }
    }

    mutating func face(_ point: SIMD2<Float>) {
        for _ in 0..<240 {
            guard let turn = turn(toward: point), abs(turn) > 0.08 else { return }
            step([turn > 0 ? .right : .left])
        }
    }

    mutating func go(to route: [SIMD2<Float>]) throws {
        for point in route {
            face(point)
            var arrived = false
            for _ in 0..<Self.longestLeg {
                if world.activeEvent?.callback == .darkness { playLighterScene() }
                if world.inCutscene { world.skipCutscene() }
                guard let player = world.visiblePlayer, let turn = turn(toward: point) else { break }
                lowest = min(lowest, player.position.y)
                arrived = simd_distance(player.groundPosition, point) < 0.45
                if arrived { break }

                let steering: Set<Control> = abs(turn) < 0.08 ? [] : [turn > 0 ? .right : .left]
                step(abs(turn) > 0.6 ? steering : steering.union([.forward]))
            }
            try #require(arrived, "Stuck before \(point) at \(String(describing: world.visiblePlayer?.position))")
        }
    }

    /// Watches row 23 to its end and confirms its two remarks.
    private mutating func playLighterScene() {
        for _ in 0..<(30 * 120) where world.activeEvent?.callback == .darkness {
            step([])
            if let mix = world.lighterCue {
                strikes += 1
                #expect(mix.isAudible)
            }
            guard let subtitle = world.subtitle else { continue }

            #expect(world.borderOpacity == 1)
            if remarks.last != subtitle { remarks.append(subtitle) }
            world.interact()
        }
        #expect(world.activeEvent == nil)
    }

    mutating func expectRoom(_ point: SIMD2<Float>, flag: Int) {
        for _ in 0..<140 where world.activeEvent != nil { step([]) }
        let position = world.visiblePlayer?.groundPosition ?? .zero
        #expect(simd_distance(position, point) < 0.001 && world.events.flags.contains(flag))
        #expect(world.blackOpacity > 0.95 && !world.inCutscene)
        // The camera starts behind Harry in the new room, not on the way to it.
        #expect(simd_distance(SIMD2(world.camera.position.x, world.camera.position.z), point) < 8)
        wait(41)
        #expect(world.blackOpacity == 0)
    }

    private mutating func step(_ controls: Set<Control>) {
        world.advance(seconds: 1 / 120, controls: controls, running: false)
    }

    private func turn(toward point: SIMD2<Float>) -> Float? {
        world.visiblePlayer.map { ((point - $0.groundPosition).yaw - $0.yaw).wrapped }
    }
}

private extension RoomEntry {
    static let fixture: RoomEntry = {
        // A point at the origin with a door segment, in the 12-byte record.
        let point = Data([0, 0, 0, 0, 0, 0, 0, 16, 0, 0, 0, 0])
        guard let entry = try? RoomEntry(point, point: 0) else { preconditionFailure("Invalid fixture.") }
        return entry
    }()
}
