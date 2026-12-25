import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The way from the wreck to the last strip of the courtyard, as far as row 27 needs it.
private func walkToTheNightmare() throws -> AlleyWalk {
    let world = World(
        map: try TestDisc.map(.opening), combatAssets: try TestDisc.combatAssets(), isPractice: false)
    #expect(world.combat == nil && world.combatStatus == nil && !world.isPractice)

    var walk = AlleyWalk(world)
    try walk.meetCheryl()
    try walk.go(to: [[-54, -126], [-62, -110], [-62, -60], [-61, -49], [-57.5, -47]])
    walk.approach([-56, -47])
    walk.use()
    walk.expectRoom([-96.4, -247], flag: 13)
    try walk.go(to: [
        [-92, -245.5], [-91, -238], [-91, -229.2], [-101, -229.1], [-102.5, -227.2], [-109.5, -227], [-110, -224.7],
    ])
    walk.approach([-110, -223])
    walk.use()
    walk.expectRoom([-270, -255.6], flag: 14)
    try walk.go(to: [[-267, -252], [-267, -246], [-260, -245], [-259.3, -240], [-259.3, -229.3], [-252.2, -229]])
    walk.face([-252, -221])
    return walk
}

// Row 27 and everything after it, from the last strip of the courtyard to the next map. Harry only stands there.
@Test(.needsDisc)
func nightmareRunsToTheNextMap() throws {
    var world = try walkToTheNightmare().world
    #expect(world.wheelchair.isPresent && !world.hasChangedSector && world.events.flags.contains(20))
    for _ in 0..<1200 where world.activeEvent == nil {
        world.advance(seconds: 1 / 120, controls: [.forward], running: false)
    }
    try #require(world.activeEvent?.row == 27)

    checkSleepers(world)
    checkEarlyEnd(world)
    checkScene(&world)
    checkChildren(world)
    try checkDeath(&world)

    world.reset()
    #expect(!world.hasChangedSector && !world.isSilenced && world.nextLocation == nil)
    #expect(world.combat == nil && world.events.flags.isEmpty)
}

/// The children have been there since the lighter, but nothing shows it.
private func checkSleepers(_ world: World) {
    #expect(world.sleepingChildren == 3 && world.combat == nil)
}

/// Skipping the scene leaves what watching it leaves.
private func checkEarlyEnd(_ original: World) {
    var world = original
    world.finishForExploration()
    #expect(world.activeEvent == nil && world.hasChangedSector && world.wheelchair.isRemoved)
    #expect(world.combat?.enemies.count == 3 && world.events.flags.contains(24))
}

private func checkScene(_ world: inout World) {
    var voices = [Int](), lines = 0, wasSpeaking = false, cues = [Darkness.Cue]()
    for _ in 0..<(20 * 120) where world.activeEvent != nil {
        world.advance(seconds: 1 / 120, controls: [.forward], running: false)
        if let cue = world.voiceCue { voices.append(cue) }
        if let cue = world.darknessCue { cues.append(cue) }
        let speaks = world.subtitle != nil
        // The lines belong to the view from Harry's eyes.
        if speaks {
            #expect(world.hidesHarry && world.borderOpacity == 1)
            if !wasSpeaking { lines += 1 }
        }
        wasSpeaking = speaks
    }
    #expect(world.activeEvent == nil && voices == [3, 4] && lines == 2 && cues == [.nightmare])
    #expect(world.hasChangedSector && world.wheelchair.isRemoved && !world.hidesHarry)
    #expect(world.combat?.enemies.count == 3 && world.combatStatus == nil && world.combat?.isArmed == false)
    let point = world.visiblePlayer?.groundPosition ?? .zero
    #expect(simd_distance(point, [-251.12, -218.56]) < 0.01)
}

/// The third child starts around the corner. It needs the floor and the walls of the new sector to find the way.
private func checkChildren(_ original: World) {
    var world = original, closest = Float.infinity
    for _ in 0..<(12 * 120) where world.combat?.fall == nil {
        world.advance(seconds: 1 / 120, controls: [], running: false)
        let harry = world.visiblePlayer?.groundPosition ?? .zero
        for child in world.combat?.enemies ?? [] {
            #expect(abs(child.position.y) < 0.3)
            closest = min(closest, simd_distance([child.position.x, child.position.z], harry))
        }
    }
    #expect(closest < 1 && world.musicMix?.layers[6] == 127 && world.sleepingChildren == 0)
}

private func checkDeath(_ world: inout World) throws {
    for _ in 0..<(40 * 120) where world.combat?.fall == nil {
        world.advance(seconds: 1 / 120, controls: [], running: false)
    }
    try #require(world.combat?.fall != nil)
    #expect(!world.events.flags.contains(20) && !world.events.flags.contains(25))

    for _ in 0..<(20 * 120) where !world.events.flags.contains(25) {
        world.advance(seconds: 1 / 120, controls: [], running: false)
    }
    // Row 32 silences the map, and row 33 leaves it.
    #expect(world.events.flags.contains(25) && !world.isSilenced)
    var ticks = 0, levels = 0
    while world.nextLocation == nil && ticks < 300 {
        world.advance(seconds: 1 / 120, controls: [], running: false)
        levels = max(levels, world.lostLevels)
        ticks += 1
    }
    #expect(world.nextLocation == .cafe && world.isSilenced && world.events.flags.contains(26))
    // The café goes on with the same game.
    #expect(world.departure?.flags.contains(26) == true && (world.departure?.playTime ?? 0) > 0)
    #expect(world.blackOpacity > 0.99 && levels == 24 && (110...130).contains(ticks))
}

// GameBoot_NpcInit clears the characters at every door, and MapEvent_GreyChildrenSpawn needs flag 17 and the courtyard.
@Test(.needsDisc)
func childrenWaitInTheCourtyard() throws {
    var walk = try walkToTheNightmare()
    #expect(walk.world.sleepingChildren == 3)
    try walk.go(to: [
        [-252.2, -229], [-259.3, -229.3], [-259.3, -240], [-260, -245], [-267, -246], [-267, -252], [-269.9, -255.4],
    ])
    walk.approach([-270, -257])
    walk.use()
    walk.expectRoom([-190, -224.8], flag: 14)
    #expect(walk.world.sleepingChildren == 0)
    try walk.go(to: [[-190, -226], [-189.5, -226.8], [-190, -224.7]])
    walk.approach([-190, -223])
    walk.use()
    walk.expectRoom([-270, -255.6], flag: 14)
    #expect(walk.world.sleepingChildren == 3)
}

// WorldMap_ChunkSet moves the replacement to the place of the old sector, together with its collision.
@Test(.needsDisc)
func nightmareSectorKeepsItsFloor() throws {
    let map = try TestDisc.map(.opening)
    let change = try #require(map.nightmare)
    let before = TownCollision(map: map), after = TownCollision(map: map, after: change)
    #expect(change.removed.upperBound == map.batches.count && !change.removed.isEmpty && !change.batches.isEmpty)

    func height(_ collision: TownCollision, _ x: Int, _ z: Int) -> Int {
        collision.streetSurface(SIMD2(x, z) &* 4096).height
    }
    // The passage stays, the way back to the wheelchair is closed.
    #expect(height(before, -259, 242) == 0 && height(after, -259, 242) == 0)
    #expect(height(before, -264, 244) == 0 && height(after, -264, 244) < -4096)
    // The sector where Harry stands is the same.
    #expect(height(before, -259, 232) == height(after, -259, 232))
    #expect(try TestDisc.map(.opening, loadStory: false).nightmare == nil)
}

// SysState_ReadMessage_Update. The children stand in the courtyard and live, although nobody sees them. The notes on the
// wheelchair have AreaTransitionFlag_UnfreezeWorld, row 40 does not.
@Test(.needsDisc)
func sleepingChildrenHoldTheWorld() throws {
    var walk = try walkToTheNightmare()
    walk.world.events.setFlag(24)

    /// What moves in a second of the remark: Harry, the rain, and everything that follows the clock of the picture.
    func moves(during row: Int) throws -> [Bool] {
        let trigger = walk.world.map.events.first { $0.row == row }?.trigger
        guard case let .facing(center, _, _)? = trigger, let normal = trigger?.normal else {
            throw FormatError("Row \(row) has no place.")
        }

        walk.world.player.place(
            at: center - normal * 0.3, facing: normal.yaw, collision: walk.world.collision)
        walk.use()
        let active = walk.world.activeEvent?.row, text = walk.world.subtitle
        #expect(active == row && text != nil)

        func state() -> (pose: PoseSample?, rain: String, time: Double) {
            let world = walk.world
            return (world.presentation.player?.sample, "\(world.raindrops)", world.sceneTime)
        }
        let before = state()
        walk.wait(120)
        let after = state()
        walk.world.finishForExploration()
        walk.wait(10)
        return [before.pose != after.pose, before.rain != after.rain, before.time != after.time]
    }

    #expect(try moves(during: 30) == [true, true, true])
    #expect(try moves(during: 40) == [false, false, false])
    #expect(try moves(during: 30) == [true, true, true])
}
