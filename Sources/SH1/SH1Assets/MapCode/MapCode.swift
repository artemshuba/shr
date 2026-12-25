import Foundation

/// The functions in the overlay of a map, which decide what stands in it and what happens there.
///
/// SHR runs them from the disc instead of repeating their numbers. A function that uses more of the console than the
/// calls in ``SharedFunction`` has no answer here: such a scene needs a port of its own.
package struct MapCode: Sendable {
    /// `s_MapOverlayHdr`, from the start of the overlay.
    private enum Header {
        static let room = 0x08, music = 0x14, functions = 0x24, events = 0x28
        static let initObjects = 0x40, updateObjects = 0x44, spawnEvent = 0x4c
        static let enemyGroups = 0x24c, enemies = 0x250
        static let end = 0x250 + 32 * 12
    }

    /// Variables of the main program.
    private enum Address {
        static let savegamePointer: UInt32 = 0x8002_5878, savegame: UInt32 = 0x800b_c024
        static let work: UInt32 = 0x800b_95b0
        static let eventData: UInt32 = 0x800b_c3c8
    }

    /// `s_Savegame`
    private enum Savegame {
        static let items: UInt32 = 0, itemSize: UInt32 = 4, itemCount = 40
        static let map: UInt32 = 0xa4, room: UInt32 = 0xa5, itemSlots: UInt32 = 0xab
        static let enemies: UInt32 = 0xb0, flags: UInt32 = 0x168, flagWords = 52
        static let health: UInt32 = 0x240, difficulty: UInt32 = 0x260, difficultyShift: UInt32 = 28
        static let fullHealth: UInt32 = 100 << 12
        static let noItem: UInt8 = 0xff
    }

    /// `s_SysWork`
    private enum Work {
        static let steps: UInt32 = 0x0c, positionX: UInt32 = 0x64, positionZ: UInt32 = 0x6c
        static let enemySlots: UInt32 = 0x2280, usualEnemySlots: UInt8 = 5
        static let lampPosition: UInt32 = 0x2360, lampPitch: UInt32 = 0x2370, lampYaw: UInt32 = 0x2372
        static let lampIntensity: UInt32 = 0x2378
    }

    /// `s_SpawnInfo`
    private enum EnemyRow {
        static let count = 32, group = 16, size = 12
        static let character: UInt32 = 4, yaw: UInt32 = 5, start: UInt32 = 6, difficulty: UInt32 = 7, z: UInt32 = 8
    }

    private static let base = MapEvent.overlayBase
    private static let eventSize = 12
    /// The program of the console starts here, and its file has a header before it.
    private static let executableBase = 0x8001_0000, executableHeader = 0x800
    /// Steps of an event at which a function that only shares an event function still does the same.
    private static let probes: [SIMD3<UInt32>] = [
        [1, 0, 0], [2, 0, 0], [3, 0, 0], [5, 0, 0], [0, 1, 0], [0, 3, 0],
    ]

    /// The console with the map loaded and nothing started.
    private let memory: ConsoleMemory
    private let range: Range<UInt32>
    private let mapNumber: Int

    init(overlay: Data, program: GameProgram, executable: Data, map: MapName) throws {
        try overlay.check(0, Header.end)
        var memory = ConsoleMemory()
        try memory.load(executable.dropFirst(Self.executableHeader), at: Self.executableBase)
        try memory.load(program.data, at: GameProgram.base)
        try memory.load(overlay, at: Self.base)
        self.memory = memory
        range = UInt32(Self.base)..<UInt32(Self.base + overlay.count)
        mapNumber = MapName.all.firstIndex(of: map) ?? 0
    }

    /// What the function behind a row of the event table does. Nil if the scene is the map's own.
    package func action(ofRow row: Int, slot: Int, in situation: MapSituation) -> EventAction? {
        let functions = memory.word(address(Header.functions))
        let function = memory.word(functions &+ 4 * UInt32(slot))
        guard range.contains(function), let action = action(function, row: row, at: .zero, in: situation) else {
            return nil
        }

        let isSteady = Self.probes.allSatisfy {
            self.action(function, row: row, at: $0, in: situation)?.scene == action.scene
        }
        return isSteady ? action : nil
    }

    /// What stands around Harry.
    package func surroundings(in situation: MapSituation) -> MapSurroundings {
        var machine = machine(in: situation)
        var surroundings = MapSurroundings()
        var names = [UInt32: String]()

        for header in [Header.initObjects, Header.updateObjects] {
            let function = memory.word(address(header))
            guard range.contains(function) else { continue }

            // Whatever the function has placed until it fails stands there.
            _ = try? machine.run(function) { call, memory in
                Self.note(call, in: memory, names: &names, surroundings: &surroundings)
                return Self.answer(to: call)
            }
        }

        let flags = flags(in: machine.memory)
        surroundings.setFlags = flags.subtracting(situation.flags)
        surroundings.clearedFlags = situation.flags.subtracting(flags)
        surroundings.lamp = Self.lamp(in: machine.memory)
        return surroundings
    }

    /// The enemies of the map once Harry comes into one of its rooms.
    package func enemies(in situation: MapSituation) -> EnemyTable {
        var machine = machine(in: situation)
        let slots = Address.work &+ Work.enemySlots
        machine.memory.write(Work.usualEnemySlots, at: slots)
        let table = address(Header.enemies)
        for header in [Header.initObjects, Header.spawnEvent] {
            let function = memory.word(address(header))
            guard range.contains(function) else { continue }

            _ = try? machine.run(function) { call, memory in
                Self.changeEnemies(call, table: table, memory: &memory)
                return Self.answer(to: call)
            }
        }

        let groups = address(Header.enemyGroups)
        let rows: [EnemySpawn] = (0..<EnemyRow.count).compactMap { index in
            let row = table &+ UInt32(index * EnemyRow.size), memory = machine.memory
            let start = Int(Int8(bitPattern: memory.byte(row &+ EnemyRow.start)))
            let ownCharacter = Int(Int8(bitPattern: memory.byte(row &+ EnemyRow.character)))
            let group = Int(memory.byte(groups &+ (index < EnemyRow.group ? 0 : 1)))
            let character = ownCharacter > 0 ? ownCharacter : group
            guard start != 0, character > 0 else { return nil }

            return EnemySpawn(
                row: index, character: character,
                position: Self.point(memory.signedWord(row), memory.signedWord(row &+ EnemyRow.z)),
                yaw: Float(memory.byte(row &+ EnemyRow.yaw)) * .pi / 128, start: start,
                // Four signed bits.
                difficulty: Int(Int8(bitPattern: memory.byte(row &+ EnemyRow.difficulty) << 4) >> 4))
        }
        return EnemyTable(rows: rows, slots: Int(machine.memory.byte(slots)))
    }

    /// The song that the map picks for the state of the story. Nil if its header names one, or if none changes.
    package func song(in situation: MapSituation) -> Int? {
        let function = memory.word(address(Header.music))
        guard range.contains(function) else { return nil }

        var machine = machine(in: situation), song: Int?
        _ = try? machine.run(function, arguments: [1]) { call, _ in
            if call.function == .songChange { song = call.number(0) }
            return Self.answer(to: call)
        }
        return song.flatMap { SoundCatalog.songs.contains($0) ? $0 : nil }
    }

    /// `mapRoomIdxGet`, by which a map tells its rooms apart. Zero for a map that does not.
    package func room(at position: SIMD2<Float>) -> Int {
        var machine = MapMachine(memory: memory, map: range)
        return room(at: position, machine: &machine)
    }
}

/// How a function runs.
extension MapCode {
    private func address(_ header: Int) -> UInt32 { UInt32(Self.base + header) }

    /// The console as the game leaves it to the functions of a map.
    private func machine(in situation: MapSituation) -> MapMachine {
        var machine = MapMachine(memory: memory, map: range)
        let room = room(at: situation.position, machine: &machine)
        machine.memory = memory

        let save = Address.savegame, place = Self.fixed(situation.position)
        machine.memory.write(save, at: Address.savegamePointer)
        machine.memory.write(UInt8(mapNumber), at: save &+ Savegame.map)
        machine.memory.write(UInt8(truncatingIfNeeded: room), at: save &+ Savegame.room)
        for map in 0..<MapName.all.count {
            machine.memory.write(
                map == mapNumber ? situation.enemies : .max, at: save &+ Savegame.enemies &+ 4 * UInt32(map))
        }
        write(situation.items, to: &machine.memory)
        write(situation.flags, to: &machine.memory)
        machine.memory.write(Savegame.fullHealth, at: save &+ Savegame.health)
        machine.memory.write(
            UInt32(bitPattern: Int32(situation.difficulty)) << Savegame.difficultyShift, at: save &+ Savegame.difficulty
        )
        machine.memory.write(place.x, at: Address.work &+ Work.positionX)
        machine.memory.write(place.y, at: Address.work &+ Work.positionZ)
        return machine
    }

    private func write(_ items: [Int: Int], to memory: inout ConsoleMemory) {
        let slots = items.sorted { $0.key < $1.key }.prefix(Savegame.itemCount)
        for index in 0..<Savegame.itemCount {
            let slot = Address.savegame &+ Savegame.items &+ UInt32(index) * Savegame.itemSize
            let item = index < slots.count ? slots[index] : nil
            memory.write(item.map { UInt8($0.key) } ?? Savegame.noItem, at: slot)
            memory.write(item.map { UInt8(clamping: $0.value) } ?? 0, at: slot &+ 1)
        }
        memory.write(UInt8(Savegame.itemCount), at: Address.savegame &+ Savegame.itemSlots)
    }

    private func write(_ flags: Set<Int>, to memory: inout ConsoleMemory) {
        var words = [UInt32](repeating: 0, count: Savegame.flagWords)
        for flag in flags where words.indices.contains(flag >> 5) { words[flag >> 5] |= 1 << UInt32(flag & 31) }
        for (index, word) in words.enumerated() {
            memory.write(word, at: Address.savegame &+ Savegame.flags &+ 4 * UInt32(index))
        }
    }

    private func flags(in memory: ConsoleMemory) -> Set<Int> {
        var flags = Set<Int>()
        for index in 0..<Savegame.flagWords {
            let word = memory.word(Address.savegame &+ Savegame.flags &+ 4 * UInt32(index))
            for bit in 0..<32 where word >> UInt32(bit) & 1 != 0 { flags.insert(index * 32 + bit) }
        }
        return flags
    }

    private func room(at position: SIMD2<Float>, machine: inout MapMachine) -> Int {
        let function = memory.word(address(Header.room)), place = Self.fixed(position)
        guard range.contains(function) else { return 0 }

        let room = try? machine.run(function, arguments: [place.x, place.y]) { call, _ in Self.answer(to: call) }
        return Int(Int8(truncatingIfNeeded: room ?? 0))
    }

    private func action(
        _ function: UInt32, row: Int, at steps: SIMD3<UInt32>, in situation: MapSituation
    ) -> EventAction? {
        var machine = machine(in: situation)
        let table = memory.word(address(Header.events))
        machine.memory.write(table &+ UInt32(row * Self.eventSize), at: Address.eventData)
        for step in 0..<3 {
            machine.memory.write(steps[step], at: Address.work &+ Work.steps &+ 4 * UInt32(step))
        }

        var scenes = [EventAction.Scene](), usedItems = [Int](), isKnown = true
        let result = try? machine.run(function) { call, memory in
            if call.function == .itemRemove {
                usedItems.append(call.number(0))
                // Whether Harry had it.
                return situation.items[call.number(0)] == nil ? 0 : 1
            }

            if let scene = Self.scene(call, in: memory) { scenes.append(scene) } else { isKnown = false }
            return 0
        }
        guard result != nil, isKnown, scenes.count == 1 else { return nil }

        let flags = flags(in: machine.memory)
        return EventAction(
            scene: scenes[0], usedItems: usedItems, setFlags: flags.subtracting(situation.flags),
            clearedFlags: situation.flags.subtracting(flags))
    }
}

/// What the calls mean.
extension MapCode {
    /// Q12, with Z on the axis of the original.
    private static func fixed(_ point: SIMD2<Float>) -> SIMD2<UInt32> {
        func word(_ value: Float) -> UInt32 { UInt32(bitPattern: Int32((value * 4096).rounded())) }
        return [word(point.x), word(-point.y)]
    }

    private static func point(_ x: Int, _ z: Int) -> SIMD2<Float> { SIMD2(Float(x), -Float(z)) / 4096 }

    private static func vector(_ pointer: UInt32, in memory: ConsoleMemory) -> SIMD3<Float> {
        SIMD3(
            Float(memory.signedWord(pointer)), Float(memory.signedWord(pointer &+ 4)),
            Float(memory.signedWord(pointer &+ 8))) / 4096
    }

    /// The mathematics that a function relies on. Everything else gets zero.
    private static func answer(to call: MapCall) -> UInt32 {
        let first = Double(call.number(0)), turn = 2 * Double.pi / 4096
        let value: Double
        switch call.function {
        case .sine: value = sin(first * turn) * 4096
        case .cosine: value = cos(first * turn) * 4096
        case .squareRoot: value = max(first, 0).squareRoot().rounded(.down)
        case .arcTangent: value = atan2(first, Double(call.number(1))) / turn
        default: return 0
        }
        return UInt32(bitPattern: Int32(value.rounded()))
    }

    /// Nil as long as no function has placed one.
    private static func lamp(in memory: ConsoleMemory) -> MapLamp? {
        func angle(_ address: UInt32) -> Float {
            Float(Int16(bitPattern: memory.half(Address.work &+ address))) * .pi / 2048
        }

        let position = vector(Address.work &+ Work.lampPosition, in: memory)
        guard position != .zero else { return nil }

        return MapLamp(
            position: position * [1, -1, -1],
            direction: MapLamp.direction(pitch: angle(Work.lampPitch), yaw: angle(Work.lampYaw)), environment: .on,
            intensity: memory.signedWord(Address.work &+ Work.lampIntensity))
    }

    private static func scene(_ call: MapCall, in memory: ConsoleMemory) -> EventAction.Scene? {
        switch call.function {
        case .messageWithSound:
            let place = vector(call.arguments[2], in: memory)
            return .remark(message: call.number(0), sound: call.number(1), place: place * [1, -1, -1])
        case .picture:
            return .picture(
                PictureScene(
                    file: call.number(0), worldFade: call.number(1), pictureFade: call.number(2), message: nil,
                    dimmedMessage: nil))
        case .messageOverPicture:
            return .picture(
                PictureScene(
                    file: call.number(0), worldFade: call.number(1), pictureFade: call.number(2),
                    message: call.number(3), dimmedMessage: nil))
        case .messageOverDimmedPicture:
            // MapMsgReturnCode_None
            let message = call.number(3) == 0 ? nil : call.number(3)
            return .picture(
                PictureScene(
                    file: call.number(0), worldFade: call.number(1), pictureFade: call.number(2),
                    message: message, dimmedMessage: call.number(4)))
        case .itemTake:
            return .item(call.number(0), count: call.number(1), flag: call.number(2), message: call.number(3))
        case .commonItemTake:
            return EventAction.Supply(rawValue: call.number(0)).map { .supply($0, flag: call.number(1)) }
        case .paperMapTake: return .paperMap(call.number(0), flag: call.number(1), message: call.number(2))
        default: return nil
        }
    }

    private static func note(
        _ call: MapCall, in memory: ConsoleMemory, names: inout [UInt32: String],
        surroundings: inout MapSurroundings
    ) {
        switch call.function {
        case .modelName: names[call.arguments[0]] = memory.text(at: call.arguments[1], limit: 8)
        case .addObject:
            guard let name = names[call.arguments[0]] else { break }

            let turn = (0..<3).map { Int32(Int16(bitPattern: memory.half(call.arguments[2] &+ 2 * $0))) }
            let object = PlacedObject(
                model: name, position: vector(call.arguments[1], in: memory), turn: SIMD3(turn))
            if !surroundings.objects.contains(object) { surroundings.objects.append(object) }
        case .lightPresets: surroundings.lights = [call.number(0), call.number(1)]
        case .flashlightOff: surroundings.turnsFlashlightOff = true
        case .surfacesOn: surroundings.surfaces |= call.number(0) & 0xffff
        case .surfacesOff: surroundings.surfaces = surroundings.surfaces & ~call.number(0) | 1
        case nil: surroundings.unknownCalls.insert(call.address)
        default: break
        }
    }

    /// Chara_SpawnFlagsSet and Chara_SpawnPositionSet. The group of a character is the first one with its number.
    private static func changeEnemies(_ call: MapCall, table: UInt32, memory: inout ConsoleMemory) {
        guard call.function == .spawnFlags || call.function == .spawnPosition else { return }

        let groups = UInt32(base + Header.enemyGroups)
        let group = memory.byte(groups) == UInt8(truncatingIfNeeded: call.number(0)) ? 0 : 1
        let row = table &+ UInt32((group * EnemyRow.group + call.number(1) & 31) * EnemyRow.size)
        if call.function == .spawnFlags {
            memory.write(UInt8(truncatingIfNeeded: call.number(2)), at: row &+ EnemyRow.start)
        } else {
            memory.write(call.arguments[2], at: row)
            memory.write(call.arguments[3], at: row &+ EnemyRow.z)
        }
    }
}
