import Foundation

/// The functions in the overlay of a map, which decide what stands in it and what happens there.
///
/// SHR runs them from the disc instead of repeating their numbers. A function that uses more of the console than the
/// calls in ``SharedFunction`` has no answer here: such a scene needs a port of its own.
package struct MapCode: Sendable {
    private typealias Header = ConsoleLayout.Header
    private typealias Address = ConsoleLayout.Address
    private typealias Work = ConsoleLayout.Work
    private typealias EnemyRow = ConsoleLayout.EnemyRow

    private static let base = MapEvent.overlayBase
    /// The program of the console starts here, and its file has a header before it.
    private static let executableBase = 0x8001_0000, executableHeader = 0x800
    /// The last room draws so much itself that SHR reads it there, see ``LastRoomDrawing``.
    private static let lastRoom = MapName(7, 3)
    private static let hiddenRoom = MapName(7, 2)
    private static let mall = MapName(4, 3)
    /// The last scene of the lighthouse, func_800D0500. The door with the plates in the hospital, func_800D17F8. The panels
    /// of nowhere, func_800D9C9C and func_800DFDDC.
    private static let facedMaps: Set = [lighthouse, MapName(3, 3), MapName(7, 1), hiddenRoom]
    private static let sewer = MapName(5, 0), bar = MapName(5, 2)
    private static let resort = MapName(6, 0), lighthouse = MapName(6, 2), park = MapName(6, 4)
    /// func_800D1EB8 of the lighthouse, which prepares the pictures of the light. ``PaintedGroundSheet`` has them.
    private static let spreadLight: UInt32 = 0x800d_3c70
    /// SHR has the fire of this one itself.
    private static let boilerRoom = MapName(1, 5)
    /// `return 0;`
    private static let doesNothing: [UInt32] = [0x03e0_0008, 0x0000_1021]
    /// Steps of an event at which a function that only shares an event function still does the same.
    private static let probes: [SIMD3<UInt32>] = [
        [1, 0, 0], [2, 0, 0], [3, 0, 0], [5, 0, 0], [0, 1, 0], [0, 3, 0],
    ]

    /// The console with the map loaded and nothing started.
    let memory: ConsoleMemory
    let range: Range<UInt32>
    /// What runs in a ``MapProgram``: ``range`` without the functions that SHR replaces.
    let running: [Range<UInt32>]
    /// Particle_EnvironmentSet of the map, by which a scene changes the weather.
    let weatherChoice: UInt32
    /// sharedFunc_800D0B18_0_s00 of the map, by which a scene lets one weather turn into another.
    let weatherChange: UInt32
    /// Whether the map has a function for any of the particles that SHR leaves to it.
    let drawsParticles: Bool
    /// Whether fire.c burns in a scene of the map.
    let drawsFire: Bool
    /// Whether it is the mall. There func_800D7718 draws televisions, and the larva breaks the floor: ``FloorWork``.
    let isMall: Bool
    /// Whether it is the sewer below the resort. There func_800D6414 lets the water splash as a key falls into it.
    let hasSpray: Bool
    /// Whether functions of the map draw pieces of a picture over another one: ``PictureFace``.
    let drawsFaces: Bool
    /// Whether it is the amusement park, whose functions draw light over the picture: ``ScreenShape``.
    let drawsShapes: Bool
    /// Whether it is the last part of nowhere, where the scene in the hidden room dissolves: ``Afterimage/keeps``.
    let keepsPictures: Bool
    /// Whether it is the bar, where Harry shoots the only Mumbler that a scene brings. SHR moves all the others.
    let hasDyingMumbler: Bool
    /// The ground that a function of the map draws. Nil for most maps.
    let ground: PaintedGround.Look?
    let mapNumber: Int

    init(overlay: Data, program: GameProgram, executable: Data, map: MapName) throws {
        try overlay.check(0, Header.end)
        var memory = ConsoleMemory()
        try memory.load(executable.dropFirst(Self.executableHeader), at: Self.executableBase)
        try memory.load(program.data, at: GameProgram.base)
        try memory.load(overlay, at: Self.base)
        range = UInt32(Self.base)..<UInt32(Self.base + overlay.count)
        weatherChoice = memory.word(Header.address(Header.weatherChoice))
        weatherChange = memory.word(Header.address(Header.weatherChange))
        let ownParticles = ParticleTable.Kind.allCases.filter { !$0.isFire }.compactMap(\.place)
        drawsParticles =
            ownParticles.contains { [memory] in memory.word(Header.address($0)) != 0 }
            || Self.isCalled(ConsoleLayout.Particle.glow, in: range, of: memory)
        drawsFire = map != Self.boilerRoom && memory.word(Header.address(Header.drawFlame)) != 0
        isMall = map == Self.mall
        hasSpray = map == Self.sewer
        drawsFaces = Self.facedMaps.contains(map)
        drawsShapes = map == Self.park
        keepsPictures = map == Self.hiddenRoom
        hasDyingMumbler = map == Self.bar
        ground = map == Self.lighthouse ? .light : map == Self.resort ? .changing : nil
        let drawings = map == Self.lastRoom ? LastRoomDrawing.allCases.map(\.rawValue) : []
        let floorWork = isMall ? FloorWork.allCases.map(\.rawValue) : []
        let pictures = map == Self.lighthouse ? [Self.spreadLight] : []
        running = Self.cut(drawings + floorWork + pictures + [weatherChoice, weatherChange], from: range)

        // SHR lets it rain and snow by itself. A scene that starts the weather would draw it.
        let weather = memory.word(Header.address(Header.weather))
        if range.contains(weather) {
            for (index, instruction) in Self.doesNothing.enumerated() {
                memory.write(instruction, at: weather &+ 4 * UInt32(index))
            }
        }
        memory.write(Work.fullLamp, at: Address.work &+ Work.lampIntensity)
        self.memory = memory
        mapNumber = MapName.all.firstIndex(of: map) ?? 0
    }

    /// What is left of the code of the map without some of its functions. A call to one of them leaves it then.
    static func cut(_ functions: [UInt32], from range: Range<UInt32>) -> [Range<UInt32>] {
        var rest = [Range<UInt32>](), start = range.lowerBound
        for entry in functions.filter(range.contains).sorted() {
            rest.append(start..<entry)
            start = entry + 4
        }
        return rest + [start..<range.upperBound]
    }

    /// Whether any instruction calls a function.
    private static func isCalled(_ function: UInt32, in range: Range<UInt32>, of memory: ConsoleMemory) -> Bool {
        /// `jal`, whose lower bits are the word of the target.
        let call = 0x0c00_0000 | (function & 0x0fff_ffff) >> 2
        return stride(from: range.lowerBound, to: range.upperBound, by: 4).contains { memory.word($0) == call }
    }

    /// What the function behind a row of the event table does. Nil if the scene is the map's own.
    package func action(ofRow row: Int, slot: Int, in situation: MapSituation) -> EventAction? {
        let functions = memory.word(Header.address(Header.functions))
        let function = memory.word(functions &+ 4 * UInt32(slot))
        guard range.contains(function), let action = action(function, row: row, at: .zero, in: situation) else {
            return nil
        }

        let isSteady = Self.probes.allSatisfy {
            self.action(function, row: row, at: $0, in: situation)?.scene == action.scene
        }
        return isSteady ? action : nil
    }

    /// What the function in a slot calls that no scene of SHR can answer, by the addresses.
    func missingCalls(ofSlot slot: Int) -> Set<UInt32> {
        let functions = memory.word(Header.address(Header.functions))
        return MapProgram.unknownCalls(of: memory.word(functions &+ 4 * UInt32(slot)), in: self)
    }

    /// The function that moves a character, by its `e_CharaId`.
    func mover(of character: Int) -> UInt32? {
        let function = memory.word(Header.address(Header.characters + 4 * character))
        return range.contains(function) ? function : nil
    }

    /// What the functions of the world call that SHR cannot answer.
    package var missingWorldCalls: Set<UInt32> {
        [Header.initObjects, Header.updateObjects, Header.updateShapes].reduce(into: []) { calls, header in
            let function = memory.word(Header.address(header))
            if range.contains(function) { calls.formUnion(MapProgram.unknownCalls(of: function, in: self)) }
        }
    }

    /// The calls of a scene that SHR lets pass without showing what they draw.
    package func hiddenCalls(ofSlot slot: Int) -> Set<UInt32> {
        let functions = memory.word(Header.address(Header.functions))
        return MapProgram.calls(of: memory.word(functions &+ 4 * UInt32(slot)), in: self)
            .filter { SharedFunction(rawValue: $0)?.isMissing == true }
    }

    /// The songs that the functions of the map begin by their numbers.
    var sceneSongs: [Int] {
        /// Bgm_NewSongPlay and Bgm_CrossfadeToTrack.
        let calls: Set<UInt32> = [0x0c02_1ea2, 0x0c02_1eaf]
        /// `addiu a0, zero, number`, which stands right before or after the call.
        let argument: UInt32 = 0x2404, reach = -3...1
        var songs = [Int]()
        let addresses = stride(from: range.lowerBound, to: range.upperBound, by: 4)
        for address in addresses where calls.contains(memory.word(address)) {
            let near = reach.reversed().map { memory.word(address &+ UInt32(bitPattern: Int32(4 * $0))) }
            guard let number = near.first(where: { $0 >> 16 == argument }).map({ Int($0 & 0xffff) }) else { continue }

            if SoundCatalog.songs.contains(number), !songs.contains(number) { songs.append(number) }
        }
        return songs
    }

    /// The characters that the functions of the map move and those that SHR leaves to them for a scene, by `e_CharaId`.
    package var actors: [Int] {
        (0..<Header.characterCount).filter {
            ConsoleMemory.isActor(UInt8($0)) && mover(of: $0) != nil
                && ($0 != ConsoleLayout.Character.mumbler || hasDyingMumbler)
        }
    }

    /// What stands around Harry.
    package func surroundings(in situation: MapSituation) -> MapSurroundings {
        var machine = machine(in: situation)
        var surroundings = MapSurroundings()
        var names = [UInt32: String]()

        for header in [Header.initObjects, Header.updateObjects] {
            let function = memory.word(Header.address(header))
            guard range.contains(function) else { continue }

            // Whatever the function has placed until it fails stands there.
            _ = try? machine.run(function) { call, memory in
                Self.note(call, in: memory, names: &names, surroundings: &surroundings)
                return Self.answer(to: call)
            }
        }

        let flags = machine.memory.flags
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
        for header in [Header.initObjects, Header.spawnEvent] {
            let function = memory.word(Header.address(header))
            guard range.contains(function) else { continue }

            _ = try? machine.run(function) { call, memory in
                Self.changeEnemies(call, memory: &memory)
                return Self.answer(to: call)
            }
        }

        return EnemyTable(in: machine.memory)
    }

    /// The song that the map picks for the state of the story. Nil if its header names one, or if none changes.
    package func song(in situation: MapSituation) -> Int? {
        let function = memory.word(Header.address(Header.music))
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
        var machine = MapMachine(memory: memory, code: [range])
        return room(at: position, machine: &machine)
    }
}

/// How a function runs.
extension MapCode {
    /// The console as the game leaves it to the functions of a map.
    private func machine(in situation: MapSituation) -> MapMachine {
        var machine = MapMachine(memory: memory, code: [range])
        let room = room(at: situation.position, machine: &machine)
        machine.memory = memory

        machine.memory.write(situation)
        machine.memory.write(map: mapNumber, room: room)
        machine.memory.write(
            enemies: MapName.all.indices.map { $0 == mapNumber ? situation.enemies : .max })
        return machine
    }

    private func room(at position: SIMD2<Float>, machine: inout MapMachine) -> Int {
        let function = memory.word(Header.address(Header.room)), place = ConsoleMemory.fixed(position)
        guard range.contains(function) else { return 0 }

        let room = try? machine.run(function, arguments: [place.x, place.y]) { call, _ in Self.answer(to: call) }
        return Int(Int8(truncatingIfNeeded: room ?? 0))
    }

    private func action(
        _ function: UInt32, row: Int, at steps: SIMD3<UInt32>, in situation: MapSituation
    ) -> EventAction? {
        var machine = machine(in: situation)
        let table = memory.word(Header.address(Header.events))
        machine.memory.write(table &+ UInt32(row * Header.eventSize), at: Address.eventData)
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

        let flags = machine.memory.flags
        return EventAction(
            scene: scenes[0], usedItems: usedItems, setFlags: flags.subtracting(situation.flags),
            clearedFlags: situation.flags.subtracting(flags))
    }
}

/// What the calls mean.
extension MapCode {
    /// The mathematics that a function relies on. Everything else gets zero.
    static func answer(to call: MapCall) -> UInt32 {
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

    /// Nil while Harry carries it: no function has placed one yet, or Game_FlashlightAttribsSet has given it back.
    static func lamp(in memory: ConsoleMemory) -> MapLamp? {
        func angle(_ address: UInt32) -> Float {
            Float(Int16(bitPattern: memory.half(Address.work &+ address))) * .pi / 2048
        }

        let position = memory.vector(at: Address.work &+ Work.lampPosition)
        guard position != .zero, memory.word(Address.work &+ Work.lampBone) == 0 else { return nil }

        return MapLamp(
            position: position * [1, -1, -1],
            direction: MapLamp.direction(pitch: angle(Work.lampPitch), yaw: angle(Work.lampYaw)), environment: .on,
            intensity: memory.signedWord(Address.work &+ Work.lampIntensity))
    }

    private static func scene(_ call: MapCall, in memory: ConsoleMemory) -> EventAction.Scene? {
        switch call.function {
        case .messageWithSound:
            let place = memory.vector(at: call.arguments[2])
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

    static func note(
        _ call: MapCall, in memory: ConsoleMemory, names: inout [UInt32: String],
        surroundings: inout MapSurroundings
    ) {
        switch call.function {
        case .modelName: names[call.arguments[0]] = memory.text(at: call.arguments[1], limit: 8)
        case .addObject:
            guard let name = names[call.arguments[0]] else { break }

            let turn = (0..<3).map { Int32(Int16(bitPattern: memory.half(call.arguments[2] &+ 2 * $0))) }
            let object = PlacedObject(
                model: name, position: memory.vector(at: call.arguments[1]), turn: SIMD3(turn))
            if !surroundings.objects.contains(object) { surroundings.objects.append(object) }
        case .lightPresets:
            surroundings.lights = [call.number(0), call.number(1)]
            surroundings.nextLights = nil
        case .lightChange: surroundings.nextLights = [call.number(0), call.number(1)]
        case .flashlightOff: surroundings.turnsFlashlightOff = true
        case .surfacesOn: surroundings.surfaces |= call.number(0) & 0xffff
        case .surfacesOff: surroundings.surfaces = surroundings.surfaces & ~call.number(0) | 1
        case nil: surroundings.unknownCalls.insert(call.address)
        default: break
        }
    }

    /// Chara_SpawnFlagsSet and Chara_SpawnPositionSet. The group of a character is the first one with its number.
    static func changeEnemies(_ call: MapCall, memory: inout ConsoleMemory) {
        guard call.function == .spawnFlags || call.function == .spawnPosition else { return }

        let table = Header.address(Header.enemies), groups = Header.address(Header.enemyGroups)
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
