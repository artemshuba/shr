import Foundation

/// The functions of a map at work while Harry is there. Unlike ``MapCode``, it keeps what they remember.
///
/// Its scenes run picture by picture, together with the helpers of the main program that only count steps and pass on
/// what a scene wants. Everything that they show, sound or change comes out as a ``ProgramRequest``.
package struct MapProgram: Sendable {
    /// Meters a second for every second of a fall.
    private static let gravity = 9.8

    private typealias Address = ConsoleLayout.Address
    private typealias Work = ConsoleLayout.Work
    private typealias Character = ConsoleLayout.Character
    private typealias Header = ConsoleLayout.Header

    /// The functions of the main program that run with the map.
    static let helpers: [Range<UInt32>] = [
        // Random numbers.
        0x8001_2098..<0x8001_211c,
        // Anim_InfoGet to Anim_BlendEaseOut.
        0x8004_435c..<0x8004_4958,
        // Player_FootstepSfxPlay and func_80071620.
        0x8007_0fd0..<0x8007_13b8,
        // Player_AnimUpdate
        0x8007_1550..<0x8007_18d0,
        // The starts of Harry's clips, Player_FootstepSfxGet and distances.
        0x8007_f71c..<0x8007_ffe4,
        // The Event functions up to Event_PathWaypointSet. Those need a Harry that walks by himself.
        0x8008_5958..<0x8008_61dc,
        // Event_PaperMapCmd to Event_PaperMapTake.
        0x8008_6394..<0x8008_7a88,
    ]
    /// Player_AnimUpdate
    private static let moveHarry: UInt32 = 0x8007_1550
    /// The first of the clips that belong to a map: ANIM_STATUS(38, false).
    private static let firstMapClip: UInt8 = 76
    private static let bothClipFlags: UInt16 = 3
    /// `SysState_Gameplay` and `SysState_EventCallback`.
    private static let gameplay: UInt32 = 0, scene: UInt32 = 10
    /// The pictures of the console last two of its fields.
    private static let pictureFields: UInt32 = 2
    /// SysFlag_NoEnemySpawn
    private static let banBit: UInt32 = 1 << 4
    /// The buttons that this program gives the three actions of a message.
    private static let accept: UInt32 = 1 << 14, cancel: UInt32 = 1 << 12, skip: UInt32 = 1 << 3
    /// The directions of the cross and those of the stick, pressed lightly and hard.
    private static let up: UInt32 = 1 << 4 | 1 << 16 | 1 << 24, down: UInt32 = 1 << 6 | 1 << 18 | 1 << 26

    private let code: MapCode
    private var machine: MapMachine
    private var decoder = CallDecoder()
    /// What the last picture of the world was made of.
    package private(set) var surroundings = MapSurroundings()
    /// What Harry does if a scene directs him.
    package private(set) var harry: HarryMotion?

    /// The enemies of the room as the functions have left them.
    package var enemies: EnemyTable { EnemyTable(in: machine.memory) }

    package init(_ code: MapCode) {
        self.code = code
        machine = MapMachine(memory: code.memory, code: [code.range] + Self.helpers)
        machine.memory.write(Address.game, at: Address.gamePointer)
        machine.memory.write(Address.game &+ ConsoleLayout.Game.pad, at: Address.padPointer)
        machine.memory.write(UInt16(Self.accept), at: Address.game &+ ConsoleLayout.Game.accept)
        machine.memory.write(UInt16(Self.cancel), at: Address.game &+ ConsoleLayout.Game.cancel)
        machine.memory.write(UInt16(Self.skip), at: Address.game &+ ConsoleLayout.Game.skip)
        machine.memory.write(Self.pictureFields, at: Address.pictureLength)
        prepareHarry()
    }

    /// The calls of a function that have no answer here, by their addresses.
    static func unknownCalls(of function: UInt32, in code: MapCode) -> Set<UInt32> {
        CallScan(of: function, in: code.memory, code: [code.range] + helpers).calls
            .filter { SharedFunction(rawValue: $0) == nil }
    }
}

/// What the game runs.
extension MapProgram {
    package typealias Answer = (ProgramRequest) -> Int

    /// Harry comes into a room: Map_WorldObjectsInit and the function that places the enemies.
    package mutating func enter(_ state: inout ProgramState, answer: Answer) {
        write(state)
        machine.memory.write(Work.usualEnemySlots, at: Address.work &+ Work.enemySlots)
        for header in [Header.initObjects, Header.spawnEvent] {
            call(machine.memory.word(Header.address(header)), answer: answer)
        }
        read(&state)
    }

    /// Map_WorldObjectsUpdate, once for each picture.
    package mutating func updateWorld(_ state: inout ProgramState, answer: Answer) {
        write(state)
        surroundings.objects = []
        surroundings.turnsFlashlightOff = false
        call(machine.memory.word(Header.address(Header.updateObjects)), answer: answer)
        surroundings.lamp = MapCode.lamp(in: machine.memory)
        read(&state)
    }

    /// Selects a row of the event table. Its function runs from the next picture on.
    package mutating func begin(row: Int) {
        let work = Address.work, table = machine.memory.word(Header.address(Header.events))
        machine.memory.write(table &+ UInt32(row * Header.eventSize), at: Address.eventData)
        machine.memory.write(Self.scene, at: work &+ Work.state)
        machine.memory.write(UInt32(0), at: work &+ Work.counter)
        for step in 0..<Work.stepCount { machine.memory.write(UInt32(0), at: work &+ Work.steps &+ 4 * UInt32(step)) }
        for data in 0..<Work.stepDataCount {
            machine.memory.write(UInt32(0), at: work &+ Work.stepData &+ 4 * UInt32(data))
        }
        harry = nil
    }

    /// One picture of a scene.
    ///
    /// - Returns: Whether Harry is free again.
    package mutating func runScene(slot: Int, _ state: inout ProgramState, answer: Answer) -> Bool {
        write(state)
        let table = machine.memory.word(Header.address(Header.functions))
        let ends = call(machine.memory.word(table &+ 4 * UInt32(slot)), answer: answer)
        directHarry(answer: answer)
        let counter = Address.work &+ Work.counter
        machine.memory.write(machine.memory.word(counter) &+ 1, at: counter)
        read(&state)
        return !ends || machine.memory.word(Address.work &+ Work.state) == Self.gameplay
    }

    /// The function of the header that places something to hit, such as a padlock.
    package mutating func placeTarget(_ state: ProgramState) -> Bool {
        let function = machine.memory.word(Header.address(Header.hiddenTarget))
        guard code.range.contains(function) else { return false }

        write(state)
        return (try? machine.run(function) { call, _ in MapCode.answer(to: call) }).map { $0 != 0 } ?? false
    }
}

/// How a function runs.
extension MapProgram {
    /// - Returns: False for a function that fails or is not there.
    @discardableResult
    private mutating func call(_ function: UInt32, arguments: [UInt32] = [], answer: Answer) -> Bool {
        guard code.range.contains(function) || Self.helpers.contains(where: { $0.contains(function) }) else {
            return false
        }

        var decoder = decoder, notes = surroundings
        let result = try? machine.run(function, arguments: arguments) { call, memory in
            MapCode.note(call, in: memory, names: &decoder.names, surroundings: &notes)
            switch decoder.decode(call, in: &memory) {
            case .answer(let value): return value
            case .request(let request):
                let value = answer(request)
                if case .message = request, value > ProgramRequest.MessageAnswer.goesOn.rawValue {
                    CallDecoder.endQuestion(in: &memory)
                }
                return UInt32(bitPattern: Int32(truncatingIfNeeded: value))
            }
        }
        self.decoder = decoder
        surroundings = notes
        return result != nil
    }

    private mutating func write(_ state: ProgramState) {
        let work = Address.work, harry = work &+ Work.harry
        machine.memory.write(state.situation, health: UInt32(bitPattern: Int32(state.health)))
        machine.memory.write(enemies: state.enemies)
        machine.memory.write(map: code.mapNumber, room: code.room(at: state.situation.position))
        machine.memory.write(ConsoleMemory.fixed(-state.height), at: harry &+ Character.y)
        machine.memory.write(UInt16(truncatingIfNeeded: state.yaw), at: harry &+ Character.yaw)
        machine.memory.write(UInt32(bitPattern: Int32(state.health)), at: harry &+ Character.health)
        machine.memory.write(UInt16(state.isStanding ? 0 : 1), at: harry &+ Character.walkingSpeed)
        machine.memory.write(UInt8(state.isHarryDirected ? 1 : 0), at: Address.isHarryDirected)

        machine.memory.write(UInt32(state.elapsed), at: Address.realTime)
        machine.memory.write(UInt32(state.worldTime), at: Address.worldTime)
        machine.memory.write(UInt32(Double(state.elapsed) * Self.gravity), at: Address.gravity)
        machine.memory.write(UInt32(state.fade.rawValue), at: Address.fade)
        machine.memory.write(UInt32(state.bars.rawValue), at: work &+ Work.bars)
        machine.memory.write(UInt32(0), at: work &+ Work.pictureFlags)
        write(keys: state.keys)
        write(healthAround: state.healthAround)
        decoder.floor = state.floor
    }

    private mutating func write(keys: Set<ProgramState.Key>) {
        let buttons = keys.reduce(UInt32(0)) { bits, key in
            switch key {
            case .accept: bits | Self.accept
            case .cancel: bits | Self.cancel
            case .skip: bits | Self.skip
            case .up: bits | Self.up
            case .down: bits | Self.down
            }
        }
        let pad = Address.game &+ ConsoleLayout.Game.pad
        machine.memory.write(buttons, at: pad &+ ConsoleLayout.Game.held)
        machine.memory.write(buttons, at: pad &+ ConsoleLayout.Game.clicked)
    }

    private mutating func write(healthAround: [Int]) {
        for slot in 0..<Work.enemyCount {
            let enemy = Address.work &+ Work.enemies &+ UInt32(slot) * Character.size
            let health = healthAround.indices.contains(slot) ? healthAround[slot] : nil
            // Any kind of enemy counts for the functions that look here.
            machine.memory.write(UInt8(health == nil ? 0 : 2), at: enemy &+ Character.kind)
            machine.memory.write(UInt32(bitPattern: Int32(health ?? 0)), at: enemy &+ Character.health)
        }
    }

    private mutating func read(_ state: inout ProgramState) {
        let memory = machine.memory, work = Address.work, harry = work &+ Work.harry
        state.situation.flags = memory.flags
        state.enemies = memory.enemies(count: state.enemies.count)
        if state.enemies.indices.contains(code.mapNumber) { state.situation.enemies = state.enemies[code.mapNumber] }
        let place = memory.vector(at: harry &+ Character.x)
        state.situation.position = [place.x, -place.z]
        state.height = -place.y
        state.yaw = memory.signedHalf(harry &+ Character.yaw)
        state.worldTime = memory.signedWord(Address.worldTime)
        state.fadeSpeed = memory.signedWord(Address.fadeSpeed)
        state.isHarryDirected = memory.byte(Address.isHarryDirected) != 0
        state.isHarryVisible = memory.half(harry &+ Character.clipFlags) & 2 != 0
        state.isWorldHidden = memory.word(work &+ Work.pictureFlags) & 1 != 0
        state.bansEnemies = memory.word(work &+ Work.sceneFlags) & Self.banBit != 0
        state.lightShare = decoder.lightShare(in: memory)
        readFade(&state)
        readBars(&state)
    }

    /// Screen_FadeUpdate goes on from the state that a function has set. The white bit makes no difference to the steps.
    private mutating func readFade(_ state: inout ProgramState) {
        let status = memoryWord(Address.fade) & 7
        state.restartsFade = status == 2 || status == 6
        switch status {
        case 0, 1: state.fade = .clear
        case 2, 3: state.fade = .covers
        case 4:
            machine.memory.write(UInt32(0), at: Address.fadeSpeed)
            state.fadeSpeed = 0
            state.fade = .black
        case 5: state.fade = .black
        default: state.fade = .reveals
        }
    }

    /// Screen_CutsceneCameraStateUpdate
    private func readBars(_ state: inout ProgramState) {
        state.bars =
            switch memoryWord(Address.work &+ Work.bars) {
            case 18, 19: .appear
            case 20, 21: .shown
            case 22, 23: .leave
            default: .hidden
            }
    }

    private func memoryWord(_ address: UInt32) -> UInt32 { machine.memory.word(address) }
}

/// Harry in a scene.
extension MapProgram {
    private mutating func prepareHarry() {
        let harry = Address.work &+ Work.harry, extra = Address.work &+ Work.harryExtra
        let clips = machine.memory.word(Header.address(Header.harryClips))
        for model in [harry, extra] {
            machine.memory.write(Self.firstMapClip, at: model &+ Character.firstMapClip)
            machine.memory.write(Self.bothClipFlags, at: model &+ Character.clipFlags)
            machine.memory.write(Address.harryBaseClips, at: model &+ Character.baseClips)
            machine.memory.write(clips, at: model &+ Character.mapClips)
        }
        copyClips(from: clips)
    }

    /// func_8007E8C0. Harry's clips are one table, which the map continues. An empty row ends its part.
    private mutating func copyClips(from clips: UInt32) {
        guard code.range.contains(clips) else { return }

        let size = ConsoleLayout.Clip.size
        var source = clips, target = Address.harryBaseClips &+ UInt32(Self.firstMapClip) * size
        while code.range.contains(source), machine.memory.word(source) != 0 {
            for offset in stride(from: 0, to: size, by: 4) {
                machine.memory.write(machine.memory.word(source &+ offset), at: target &+ offset)
            }
            source &+= size
            target &+= size
        }
    }

    /// Player_Update without his walk: what his state does, and then his clip.
    private mutating func directHarry(answer: Answer) {
        harry = nil
        guard machine.memory.byte(Address.isHarryDirected) != 0, machine.memory.word(Address.worldTime) != 0 else {
            return
        }

        let work = Address.work
        let body = work &+ Work.harry, extra = work &+ Work.harryExtra, bones = work &+ Work.harryBones
        call(
            machine.memory.word(Header.address(Header.directHarry)), arguments: [body, extra, bones], answer: answer)
        harry = motion(of: body)
        call(Self.moveHarry, arguments: [body, extra, 0, bones], answer: answer)
    }

    /// Nil for the clips of every map, such as the one in which he stands.
    private func motion(of model: UInt32) -> HarryMotion? {
        let memory = machine.memory, id = memory.byte(model &+ Character.clip)
        guard id >= Self.firstMapClip else { return nil }

        func info(_ id: UInt8) -> UInt32 {
            memory.word(model &+ Character.mapClips) &+ UInt32(id - Self.firstMapClip) * ConsoleLayout.Clip.size
        }
        let link = info(id), next = memory.byte(link &+ ConsoleLayout.Clip.next)
        let isBlending = id & 1 == 0, active = isBlending ? next : id
        guard active >= Self.firstMapClip else { return nil }

        let clip = info(active)
        let first = memory.signedHalf(clip &+ ConsoleLayout.Clip.first)
        let last = memory.signedHalf(clip &+ ConsoleLayout.Clip.last)
        let share = Double(memory.signedHalf(model &+ Character.clipShare)) / 4096
        return HarryMotion(
            clip: HarryClip(
                id: Int(active), keys: min(first, last)...max(first, last),
                rate: rate(of: clip),
                loops: memory.word(clip &+ ConsoleLayout.Clip.player) == Self.loop,
                blendRate: isBlending ? rate(of: link) : nil),
            isHeld: memory.half(model &+ Character.clipFlags) & 1 == 0,
            key: isBlending ? Double(first) : Double(memory.signedWord(model &+ Character.clipTime)) / 4096,
            share: isBlending ? share : 1)
    }

    /// Keys or shares a second. Only the clips of a walk have a function there, and no scene that runs here lets Harry
    /// walk.
    private func rate(of clip: UInt32) -> Double {
        guard machine.memory.byte(clip &+ ConsoleLayout.Clip.hasOwnRate) == 0 else { return 0 }

        return Double(machine.memory.signedWord(clip &+ ConsoleLayout.Clip.rate)) / 4096
    }

    /// Anim_PlayLoop
    private static let loop: UInt32 = 0x8004_457c
}
