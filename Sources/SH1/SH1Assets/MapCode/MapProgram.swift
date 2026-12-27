import Foundation
import simd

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
    private typealias Motions = ConsoleLayout.Motions
    private typealias Header = ConsoleLayout.Header
    private typealias Fade = ConsoleLayout.Fade

    /// The functions of the main program that run with the map.
    static let helpers: [Range<UInt32>] = [
        // Rng_Rand32, Rng_Rand16, Rng_GetSeed, Rng_SetSeed and Rng_Rand12.
        0x8001_2098..<0x8001_211c,
        // Savegame_EnemyStateUpdate
        0x8003_7710..<0x8003_778c,
        // Screen_FadeProgressGet
        0x8003_1e60..<0x8003_1e74,
        // Math_MatrixTransform
        0x8003_541c..<0x8003_5470,
        // Game_FlashlightAttribsSet and Game_FlashlightIsOn.
        0x8003_e5e0..<0x8003_e634, 0x8003_e7a4..<0x8003_e7b4,
        // Anim_InfoGet to Anim_BlendEaseOut.
        0x8004_435c..<0x8004_4958,
        // vwGetViewPosition and vwGetViewAngle.
        0x8004_8520..<0x8004_8578,
        // vwRetNewVelocityToTargetVal and vwRetNewAngSpdToTargetAng.
        0x8004_8e0c..<0x8004_8f34,
        // The matrices from the world to the screen: Vw_MultiplyAndTransformMatrix, then Vw_CoordToViewSpaceMatrix,
        // Vw_CoordToWorldAndViewMatrices, Vw_WorldScreenMatrixAtPositionGet and Vw_AabbVisibleInScreenCheck.
        0x8004_9130..<0x8004_9268, 0x8004_957c..<0x8004_99bc,
        // WorldEnvRender_LightPositionGet and WorldEnvRender_LightRotationAndIntensityGet: the lamp.
        0x8005_4eb8..<0x8005_4f14,
        // Math_AngleNormalizeSigned
        0x8005_b9bc..<0x8005_b9dc,
        // func_8005C7B0, a turn that the flames do not go beyond.
        0x8005_c234..<0x8005_c254,
        // func_8005E89C, which prepares and draws the particles.
        ConsoleLayout.Particle.update..<ConsoleLayout.Particle.updateEnd,
        ConsoleLayout.Particle.glow..<ConsoleLayout.Particle.glowEnd,
        // Chara_NpcIdxGet, Chara_CollisionShapeOffsetsUpdate, Chara_MovementUpdate0 and Chara_MovementUpdate1.
        0x8005_c254..<0x8005_c7bc,
        // Player_VariableAnimDurationGet
        0x8007_02cc..<0x8007_076c,
        // Player_FootstepSfxPlay and func_80071620.
        0x8007_0fd0..<0x8007_13b8,
        // Player_AnimUpdate
        0x8007_1550..<0x8007_18d0,
        // func_8007E860: the clips of the map take the place of eight others.
        0x8007_e448..<0x8007_e4a8,
        // Player_AnimGetSomething
        0x8007_eef0..<0x8007_ef14,
        // The starts of Harry's clips, Player_FootstepSfxGet and distances.
        0x8007_f71c..<0x8007_ffe4,
        // Rng_RandQ12
        0x8008_00fc..<0x8008_0128,
        // Math_MulFixed and Math_MagnitudeShiftGet
        0x8008_04bc..<0x8008_0510,
        // Vc_LookAtPositionYGet
        0x8008_0620..<0x8008_0630,
        // vwRet3DLength
        0x8008_56fc..<0x8008_5860,
        // Event_SysStateStepIncrement to Event_PaperMapTake, and Bgm_NewSongPlay to Bgm_SongFadeOut.
        0x8008_5958..<0x8008_7d98,
        // GameFs_StfRollBinLoad to func_8009185C: the letters of the credits, and how they lie in space.
        0x8009_1354..<0x8009_16d8,
        // func_801E386C and func_801E3970 of STF_ROLL.BIN, then Credits_TextPositionSet to Credits_Text3dDraw: the
        // credits over the last picture of the visitors.
        0x801e_3880..<0x801e_3dd8, 0x801e_4300..<0x801e_5560,
        // Dms_HeaderFixOffsets to Dms_AngleLerp: the tracks of the DMS files.
        0x8008_c584..<0x8008_d000,
        // Math_RotMatrixZ to InitGeom and VectorNormalS to NG3_1, without SquareRoot0 between them.
        0x8009_6498..<0x8009_6b34, 0x8009_6c50..<0x8009_8600,
    ]
    /// Player_AnimUpdate
    private static let moveHarry: UInt32 = 0x8007_1550
    /// The first of the clips that belong to a map: ANIM_STATUS(38, false).
    private static let firstMapClip: UInt8 = 76
    private static let bothClipFlags: UInt16 = 3
    /// `SysState_Gameplay`, `SysState_StatusMenu`, `SysState_EventCallback` and `SysState_GameOver`.
    private static let gameplay: UInt32 = 0, menu: UInt32 = 2, scene: UInt32 = 10, gameOver: UInt32 = 13
    /// The pictures of the console last two of its fields.
    private static let pictureFields: UInt32 = 2
    /// The console shows as many fields in a second.
    private static let fieldRate = 50.0
    /// SysFlag_NoEnemySpawn
    private static let banBit: UInt32 = 1 << 4
    /// Where the functions of the characters look for their motions. SHR has those itself, so only the flags are here.
    private static let motions: UInt32 = 0
    /// The buttons that this program gives the three actions of a message.
    private static let accept: UInt32 = 1 << 14, cancel: UInt32 = 1 << 12, skip: UInt32 = 1 << 3
    /// The directions of the cross and those of the stick, pressed lightly and hard.
    private static let up: UInt32 = 1 << 4 | 1 << 16 | 1 << 24, down: UInt32 = 1 << 6 | 1 << 18 | 1 << 26
    private static let right: UInt32 = 1 << 5 | 1 << 17 | 1 << 25, left: UInt32 = 1 << 7 | 1 << 19 | 1 << 27

    /// `EventFlag_412`: a scene of the lighthouse has just cut, so the last picture must not shine through.
    private static let newPictureFlag = 412

    /// The clips of every map in which he stands still or idles. SHR knows them itself.
    private static let idleClips: Set<UInt8> = [0, 1, 52, 53, 54, 55]

    private let code: MapCode
    private var machine: MapMachine
    private var decoder: CallDecoder
    /// What the last picture of the world was made of.
    package private(set) var surroundings = MapSurroundings()
    /// What Harry does if a scene directs him.
    package private(set) var harry: HarryMotion?
    /// Those whom the functions have brought.
    package private(set) var actors = [ProgramActor]()
    /// What the functions of the last room have drawn in the last picture.
    package private(set) var effects = MapEffects()
    /// The particles that the map draws itself, as of the last picture.
    package private(set) var particles = ParticlePicture()
    /// The water that the scene has thrown up in the picture that it is at. A scene draws before the world does.
    private var spray = [[ParticlePicture.Corner]]()
    /// The things that the scene has placed in the picture that it is at, such as the bag of Kaufmann.
    private var sceneObjects = [PlacedObject]()
    /// The televisions of the mall that are in the last picture.
    package private(set) var televisions = [TelevisionScreen]()
    /// The ground that the map draws itself, as of the last picture.
    package private(set) var ground: PaintedGround?
    /// The same of the picture that the scene is at.
    private var sceneGround: PaintedGround?
    /// The light that the functions have laid over the last picture, from the back to the front.
    package private(set) var shapes = [ScreenShape]()
    /// The same of the picture that the scene is at.
    private var sceneShapes = [ScreenShape]()
    /// The same as ``effects`` for the picture that they are at. A scene draws before the world does.
    private var drawing = LastRoomReader()
    /// The last answer of ``leavesTrail(slot:)``.
    private var trail: (slot: Int, isLeft: Bool)?
    /// How many functions have broken off, which none of the original does. The tests watch it.
    package private(set) var failures = 0

    /// `sysStateSteps[0]`: how far the function of a scene has come.
    package var step: Int { Int(machine.memory.word(Address.work &+ Work.steps)) }

    /// The enemies of the room as the functions have left them.
    package var enemies: EnemyTable { EnemyTable(in: machine.memory) }

    /// The `e_CharaId` of those whom a scene has loaded and whose bones it may ask for.
    package var loadedCharacters: Set<Int> { Set(decoder.boneOwners.values) }

    /// - Parameters:
    ///   - skeletons: Where the bones of a character rest in the space of their parents, in Q8 metres, by its
    ///     `e_CharaId`.
    ///   - file: Reads a file of the disc by its number.
    package init(
        _ code: MapCode, skeletons: [Int: [SIMD3<Int>]], file: @escaping @Sendable (Int) -> Data?
    ) {
        self.code = code
        decoder = CallDecoder(skeletons: skeletons, file: file)
        machine = MapMachine(memory: code.memory, code: code.running + Self.helpers)
        machine.memory.write(Address.game, at: Address.gamePointer)
        machine.memory.write(Address.game, at: Address.constantGamePointer)
        machine.memory.write(Address.game &+ ConsoleLayout.Game.pad, at: Address.padPointer)
        machine.memory.write(UInt16(Self.accept), at: Address.game &+ ConsoleLayout.Game.accept)
        machine.memory.write(UInt16(Self.cancel), at: Address.game &+ ConsoleLayout.Game.cancel)
        machine.memory.write(UInt16(Self.skip), at: Address.game &+ ConsoleLayout.Game.skip)
        machine.memory.write(Self.pictureFields, at: Address.pictureLength)
        prepareHarry()
    }

    /// The calls of a function that have no answer here, by their addresses.
    static func unknownCalls(of function: UInt32, in code: MapCode) -> Set<UInt32> {
        calls(of: function, in: code).filter { SharedFunction(rawValue: $0) == nil && !code.range.contains($0) }
    }

    /// Everything that a function calls and that does not run with it.
    static func calls(of function: UInt32, in code: MapCode) -> Set<UInt32> {
        CallScan(of: function, in: code.memory, code: code.running + helpers).calls
    }
}

/// What the game runs.
extension MapProgram {
    package typealias Answer = (ProgramRequest) -> Int

    /// Harry comes into a room: the function that places the enemies.
    ///
    /// - Parameter isNewMap: Whether the map is new as well. Only then its objects go back to their places:
    ///   Map_WorldObjectsInit, which GameBoot_InGameInit calls and GameBoot_NpcInit does not.
    package mutating func enter(_ state: inout ProgramState, isNewMap: Bool, answer: Answer) {
        write(state)
        decoder.guests = []
        for slot in machine.memory.actorSlots {
            machine.memory.write(UInt8(0), at: ConsoleMemory.character(in: slot) &+ Character.kind)
        }
        if isNewMap {
            machine.memory.write(Work.usualEnemySlots, at: Address.work &+ Work.enemySlots)
            call(machine.memory.word(Header.address(Header.initObjects)), answer: answer)
        }
        call(machine.memory.word(Header.address(Header.spawnEvent)), answer: answer)
        read(&state)
    }

    /// Map_WorldObjectsUpdate and what the map draws itself, once for each picture.
    package mutating func updateWorld(_ state: inout ProgramState, answer: Answer) {
        beginPicture(state)
        surroundings.objects = sceneObjects
        sceneObjects = []
        surroundings.turnsFlashlightOff = false
        let fadeSpeed = machine.memory.signedWord(Address.fadeSpeed)
        call(machine.memory.word(Header.address(Header.updateObjects)), answer: answer)
        draw(machine.memory.word(Header.address(Header.updateShapes)), answer: answer)
        if code.isMall {
            televisions = TelevisionReader.screens(machine.geometry.projections, in: machine.memory)
        }
        moveActors(answer: answer)
        drawParticles(answer: answer)
        particles.spray = spray
        spray = []
        ground = sceneGround
        sceneGround = nil
        if code.drawsShapes {
            // The chip begins with what has come last.
            shapes = readShapes() + sceneShapes
            sceneShapes = []
        }
        drawLighthouse(answer: answer)
        surroundings.lamp = MapCode.lamp(in: machine.memory)
        let last = effects.afterimage
        effects = drawing.effects
        effects.afterimage = Afterimage(
            after: last, isLeft: effects.leavesTrail, isNear: drawing.mayLeaveTrail, look: drawing.trail,
            isKept: effects.keepsPicture)
        drawing = LastRoomReader()
        read(&state)
        if state.fadeSpeed != fadeSpeed { state.changedFadeSpeed = state.fadeSpeed }
    }

    /// A row of the enemies' table that brings somebody whom the map itself moves.
    ///
    /// - Returns: The slot. Nil if there is none left, or if the map has nothing for the character.
    package mutating func bring(_ spawn: EnemySpawn, floor: Float, to place: Int? = nil) -> Int? {
        guard moves(spawn.character), let kind = UInt8(exactly: spawn.character),
            let slot = place ?? machine.memory.freeSlot(besides: decoder.guests)
        else { return nil }

        machine.memory.bring(
            kind, to: slot, at: ConsoleMemory.fixed(spawn.position), floor: ConsoleMemory.fixed(-floor),
            yaw: Self.yaw(of: spawn),
            start: UInt8(truncatingIfNeeded: spawn.start), row: spawn.row)
        return slot
    }

    package mutating func remove(actor slot: Int) {
        machine.memory.write(UInt8(0), at: ConsoleMemory.character(in: slot) &+ Character.kind)
        actors.removeAll { $0.slot == slot }
    }

    /// SHR leaves a boss to the functions of the map: as they would have brought it, but where it is now.
    ///
    /// - Parameters:
    ///   - height: Metres above the ground plane.
    ///   - health: Q12
    ///   - meshes: The parts that the fight has shown last, as the number of WorldGfx_CharaMeshSwap.
    /// - Returns: The slot.
    package mutating func stage(
        _ enemy: StagedEnemy, as spawn: EnemySpawn, height: Float, health: Int, meshes: Int?,
        _ state: inout ProgramState
    ) -> Int? {
        write(state)
        guard let slot = bring(spawn, floor: height, to: enemy.slot) else { return nil }

        let floor = ProgramFloor(height: Int((-height * 4096).rounded()), kind: 0)
        func answer(_ request: ProgramRequest) -> Int { if case .floor = request { floor.answer } else { 0 } }
        // The first call prepares it, and what it starts with has no place in a fight that is over.
        moveActors(answer: answer)
        if let meshes { decoder.choose(meshes, for: enemy.rawValue) }
        let place = ConsoleMemory.character(in: slot), position = ConsoleMemory.fixed(spawn.position)
        machine.memory.write(position.x, at: place &+ Character.x)
        machine.memory.write(ConsoleMemory.fixed(-height), at: place &+ Character.y)
        machine.memory.write(position.y, at: place &+ Character.z)
        machine.memory.write(Self.yaw(of: spawn), at: place &+ Character.yaw)
        machine.memory.write(UInt32(bitPattern: Int32(health)), at: place &+ Character.health)
        if let value = enemy.state(isBeaten: health == 0) {
            if enemy == .monsterCybil {
                machine.memory.write(UInt32(value), at: place &+ Character.cybilState)
                // Both halves of her body begin the motion of the scene anew: func_800D9AB4.
                machine.memory.write(UInt8(0), at: place &+ Character.start)
                machine.memory.write(UInt8(0), at: Address.cybilTorso &+ Character.start)
            } else {
                machine.memory.write(UInt8(value), at: place &+ Character.control)
            }
        }
        moveActors(answer: answer)
        read(&state)
        return slot
    }

    /// Whether the functions of the map have somebody, by the `e_CharaId`.
    package func moves(_ character: Int) -> Bool {
        code.actors.contains(character)
    }

    /// In metres on the map. Nil if nobody is there any more.
    package func position(ofActor slot: Int) -> SIMD2<Float>? {
        guard machine.memory.actorSlots.contains(slot) else { return nil }

        let place = machine.memory.vector(at: ConsoleMemory.character(in: slot) &+ Character.x)
        return [place.x, -place.z]
    }

    private static func yaw(of spawn: EnemySpawn) -> UInt16 {
        UInt16(truncatingIfNeeded: Int((spawn.yaw * 2048 / .pi).rounded()))
    }

    /// Selects a row of the event table. Its function runs from the next picture on.
    ///
    /// - Parameter usedItem: The number of the thing that Harry has used to begin it.
    package mutating func begin(row: Int, usedItem: Int?) {
        let work = Address.work, table = machine.memory.word(Header.address(Header.events))
        machine.memory.write(table &+ UInt32(row * Header.eventSize), at: Address.eventData)
        machine.memory.write(UInt32(usedItem ?? 0), at: Address.usedItem)
        machine.memory.write(Self.scene, at: work &+ Work.state)
        machine.memory.write(UInt32(0), at: work &+ Work.counter)
        for step in 0..<Work.stepCount { machine.memory.write(UInt32(0), at: work &+ Work.steps &+ 4 * UInt32(step)) }
        for data in 0..<Work.stepDataCount {
            machine.memory.write(UInt32(0), at: work &+ Work.stepData &+ 4 * UInt32(data))
        }
        harry = nil
        decoder.guests = []
    }

    /// What the scene has written to the enemies that it has brought.
    private mutating func followGuests(answer: Answer) {
        var staying = [SceneEnemy]()
        for var guest in decoder.guests {
            if let spawn = machine.memory.restart(of: guest) {
                _ = answer(.restart(spawn))
                continue
            }

            if !guest.isReleased, machine.memory.isReleased(guest.slot) {
                guest.isReleased = true
                _ = answer(.release(row: guest.row))
            }
            staying.append(guest)
        }
        decoder.guests = staying
    }

    /// Whether the function in a slot can draw the last picture over the new one. The scenes out of focus also call
    /// SetDrawStp, but they draw the world beside the screen.
    private mutating func leavesTrail(slot: Int) -> Bool {
        if let trail, trail.slot == slot { return trail.isLeft }

        let table = machine.memory.word(Header.address(Header.functions))
        let calls = Self.calls(of: machine.memory.word(table &+ 4 * UInt32(slot)), in: code)
        let isBeside = calls.contains(SharedFunction.setDrawArea.rawValue) && !code.keepsPictures
        let isLeft = calls.contains(SharedFunction.drawMode.rawValue) && !isBeside
        trail = (slot, isLeft)
        return isLeft
    }

    /// One picture of a scene.
    ///
    /// - Returns: Whether Harry is free again.
    package mutating func runScene(slot: Int, _ state: inout ProgramState, answer: Answer) -> Bool {
        beginPicture(state)
        drawing = LastRoomReader()
        drawing.mayLeaveTrail = leavesTrail(slot: slot)
        let table = machine.memory.word(Header.address(Header.functions))
        machine.geometry.forgetProjections()
        // The last picture is still there until the world draws the next one.
        let shown = surroundings.objects
        surroundings.objects = []
        let ends = call(machine.memory.word(table &+ 4 * UInt32(slot)), answer: answer)
        if code.keepsPictures { drawing.readDissolve(in: machine.memory) }
        sceneObjects = surroundings.objects
        surroundings.objects = shown
        if code.hasSpray {
            spray = ParticleReader.spray(
                machine.geometry.projections, distance: state.view.projection, from: machine.memory)
        }
        if code.ground == .changing {
            let reader = PaintedGroundReader(.changing, points: machine.geometry.projections, memory: machine.memory)
            sceneGround = reader.read()
        }
        if code.drawsShapes { sceneShapes = readShapes() }
        if let things = decoder.endPicture(in: machine.memory) { _ = answer(.things(things)) }
        if code.drawsFaces {
            let faces = PictureFaceReader(pictures: decoder.pictures, memory: machine.memory).read()
            if !faces.isEmpty { _ = answer(.faces(faces)) }
        }
        followGuests(answer: answer)
        directHarry(answer: answer)
        surroundings.lamp = MapCode.lamp(in: machine.memory)
        let counter = Address.work &+ Work.counter
        machine.memory.write(machine.memory.word(counter) &+ 1, at: counter)
        read(&state)
        let next = machine.memory.word(Address.work &+ Work.state)
        // Only the last function of a game opens the menu, which shows what the player has done then.
        if ends && next == Self.menu {
            state.ending = Int(machine.memory.byte(Address.savegame &+ ConsoleLayout.Savegame.ending))
        }
        state.isGameOver = ends && next == Self.gameOver
        return !ends || [Self.gameplay, Self.menu, Self.gameOver].contains(next)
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

        var decoder = decoder, notes = surroundings, drawing = drawing
        let result = try? machine.run(function, arguments: arguments) { call, memory in
            if call.address == code.weatherChoice {
                MapClimate.Weather(rawValue: call.number(0)).map { _ = answer(.weather($0)) }
                return 0
            }
            if call.address == code.weatherChange {
                if call.number(0) == MapClimate.Weather.heavyRain.rawValue { _ = answer(.rainBegins) }
                return 0
            }
            if code.isMall, let work = FloorWork(rawValue: call.address) {
                _ = answer(work.request(call, in: memory))
                return 0
            }
            if code.range.contains(call.address) {
                LastRoomDrawing(rawValue: call.address).map { drawing.read($0, call, in: &memory) }
                return 0
            }
            drawing.follow(call)
            MapCode.note(call, in: memory, names: &decoder.names, surroundings: &notes)
            switch decoder.decode(call, in: &memory, floor: { ProgramFloor(answer: answer(.floor(at: $0))) }) {
            case .answer(let value): return value
            case .both(let request, let value):
                _ = answer(request)
                return value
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
        self.drawing = drawing
        if result == nil { failures += 1 }
        return result != nil
    }

    private func readShapes() -> [ScreenShape] { ScreenShapeReader(memory: machine.memory).read() }

    /// The shapes of every picture go to the same place again. A scene that stops the world draws on its own, so it has
    /// to begin its picture itself.
    private mutating func beginPicture(_ state: ProgramState) {
        write(state)
        machine.memory.write(Address.packets, at: Address.packetPointer)
        if code.drawsFaces || code.drawsShapes { DrawingTable.clear(in: &machine.memory) }
        decoder.beginPicture(projection: state.view.projection, elapsed: state.elapsed)
    }

    private mutating func write(_ state: ProgramState) {
        let work = Address.work, harry = work &+ Work.harry
        machine.memory.write(state.situation, health: UInt32(bitPattern: Int32(state.health)))
        machine.memory.write(enemies: state.enemies)
        machine.memory.write(map: code.mapNumber, room: code.room(at: state.situation.position))
        machine.memory.write(ConsoleMemory.fixed(-state.height), at: harry &+ Character.y)
        machine.memory.write(UInt16(truncatingIfNeeded: state.yaw), at: harry &+ Character.yaw)
        machine.memory.write(UInt32(bitPattern: Int32(state.health)), at: harry &+ Character.health)
        machine.memory.write(UInt8(state.hasFallenBackward ? 1 : 0), at: harry &+ Character.lastFall)
        // A scene that lets him walk keeps his speed itself.
        if !state.isStanding || !state.isHarryDirected {
            machine.memory.write(UInt16(state.isStanding ? 0 : 1), at: harry &+ Character.walkingSpeed)
        }
        machine.memory.write(UInt8(state.isHarryDirected ? 1 : 0), at: Address.isHarryDirected)
        // Player_PositionUpdate keeps it, which a scene that directs him replaces.
        if !state.isHarryDirected, let floor = state.lastFloor {
            machine.memory.write(UInt32(bitPattern: Int32(floor)), at: harry &+ Character.lastFloor)
        }

        machine.memory.write(UInt32(state.elapsed), at: Address.realTime)
        machine.memory.write(UInt32(state.worldTime), at: Address.worldTime)
        let fields = (Double(state.elapsed) / 4096 * Self.fieldRate).rounded()
        machine.memory.write(UInt32(max(fields, 0)), at: Address.lastPictureLength)
        machine.memory.write(UInt32(Double(state.elapsed) * Self.gravity), at: Address.gravity)
        writeFade(state)
        machine.memory.write(UInt32(state.bars.rawValue), at: work &+ Work.bars)
        machine.memory.write(UInt32(0), at: work &+ Work.pictureFlags)
        write(state.keys.union(state.heldKeys), to: ConsoleLayout.Game.held)
        write(state.keys, to: ConsoleLayout.Game.clicked)
        write(state.repeatedKeys, to: ConsoleLayout.Game.pulsed)
        write(stick: state.stick)
        machine.memory.write(healthAround: state.healthAround)
        decoder.light = state.light
        state.rider.map { machine.memory.write($0) }
        machine.memory.write(state.view)
        machine.memory.write(state.viewButton)
        machine.memory.write(
            UInt8(truncatingIfNeeded: state.seenEndings), at: Address.game &+ ConsoleLayout.Game.endings)
        machine.geometry.setScreen(distance: state.view.projection)
        writeBones(state)
        decoder.isCameraSteady = !state.view.hasCut
        decoder.bones = state.bones
        // The bones of somebody who has gone stay where they were.
        decoder.actorBones.merge(state.actorBones) { $1 }
        decoder.victimBones = state.victimBones
    }

    /// The light around the last boss follows a bone of it, func_800E1854.
    private mutating func writeBones(_ state: ProgramState) {
        guard let chest = state.bossChest else { return }

        let bone = Address.work &+ Work.characterBones &+ Work.boneSize
        machine.memory.write(
            matrix: chest.axes, offset: chest.position, at: bone &+ Work.boneMatrix)
    }

    /// - Parameter field: One of `buttonFlags`.
    private mutating func write(_ keys: Set<ProgramState.Key>, to field: UInt32) {
        let buttons = keys.reduce(UInt32(0)) { bits, key in
            switch key {
            case .accept: bits | Self.accept
            case .cancel: bits | Self.cancel
            case .skip: bits | Self.skip
            case .up: bits | Self.up
            case .down: bits | Self.down
            case .left: bits | Self.left
            case .right: bits | Self.right
            }
        }
        machine.memory.write(buttons, at: Address.game &+ ConsoleLayout.Game.pad &+ field)
    }

    private mutating func write(stick: SIMD2<Int>) {
        let pad = Address.game &+ ConsoleLayout.Game.pad
        machine.memory.write(UInt8(truncatingIfNeeded: stick.x), at: pad &+ ConsoleLayout.Game.stick)
        machine.memory.write(UInt8(truncatingIfNeeded: stick.y), at: pad &+ ConsoleLayout.Game.stick &+ 1)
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

    /// Screen_FadeReset forgets the speed once the picture is clear again.
    private mutating func writeFade(_ state: ProgramState) {
        let hasEnded = state.fade == .clear && Fade.reveals.contains(memoryWord(Address.fade) & Fade.states)
        if hasEnded { machine.memory.write(UInt32(0), at: Address.fadeSpeed) }

        machine.memory.write(UInt32(state.fade.rawValue) | (state.isFadeWhite ? Fade.white : 0), at: Address.fade)
    }

    /// Screen_FadeUpdate goes on from the state that a function has set.
    private mutating func readFade(_ state: inout ProgramState) {
        let word = memoryWord(Address.fade), status = word & Fade.states
        state.isFadeWhite = word & Fade.white != 0
        state.restartsFade = status == Fade.hides.lowerBound || status == Fade.reveals.lowerBound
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

/// The particles of the map.
extension MapProgram {
    /// func_8005E89C. It runs once without any particle, which prepares what they share and draws the running water.
    /// Then each of them draws on its own, so that its packets and its points belong together.
    private mutating func drawParticles(answer: Answer) {
        let table = ParticleTable(in: machine.memory)
        guard code.drawsParticles || code.drawsFire, table.isInUse(in: machine.memory) else {
            particles = ParticlePicture()
            return
        }

        var reader = ParticleReader()
        if code.drawsFire, ParticleTable.isBurning(in: machine.memory) {
            moveFire(answer: answer)
        } else {
            let size = Header.address(Header.particleCount)
            machine.memory.write(UInt16(0), at: size)
            // It would also draw the light on the lighthouse, see ``drawLighthouse(answer:)``.
            let flags = machine.memory.word(ConsoleLayout.Particle.flags)
            machine.memory.write(
                flags & ~ConsoleLayout.Particle.lighthouseShines, at: ConsoleLayout.Particle.flags)
            draw(ConsoleLayout.Particle.update, answer: answer)
            machine.memory.write(flags, at: ConsoleLayout.Particle.flags)
            reader.readStream(machine.geometry.projections, from: machine.memory)
            machine.memory.write(UInt16(table.count), at: size)
        }

        for slot in 0..<table.count {
            guard let kind = table.kind(of: slot, in: machine.memory), !kind.isFire || code.drawsFire,
                kind != .waitingFlame
            else { continue }

            let number = UInt32(slot), function = ParticleTable.function(of: kind, in: machine.memory)
            if kind.isFire {
                draw(function, arguments: [Address.packetPointer, number], answer: answer)
                reader.readFire(
                    isSpark: kind == .spark, machine.geometry.projections, from: machine.memory)
                continue
            }

            guard kind.sheet(subtracts: false) != nil else {
                call(function, arguments: [number], answer: answer)
                continue
            }

            // Particle_UfoUpdate leaves a trail as the light comes closer.
            if kind == .light { drawing.mayLeaveTrail = true }
            draw(function, arguments: [Address.packetPointer, number], answer: answer)
            reader.read(kind, machine.geometry.projections, from: machine.memory)
        }
        particles = reader.picture
    }

    /// The start of func_8005E89C goes through all rows and lights the flames that wait. The rest of it would draw them
    /// at once. Without their functions it draws nothing, since the maps with a fire have no other particles.
    private mutating func moveFire(answer: Answer) {
        let places = [Header.drawFlame, Header.drawSpark].map(Header.address)
        let functions = places.map { machine.memory.word($0) }
        places.forEach { machine.memory.write(UInt32(0), at: $0) }
        draw(ConsoleLayout.Particle.update, answer: answer)
        for (place, function) in zip(places, functions) { machine.memory.write(function, at: place) }
    }

    /// The end of func_8005E89C. The last picture shines through the new one as long as the light is there.
    private mutating func drawLighthouse(answer: Answer) {
        guard code.ground == .light, ParticleTable.lighthouseShines(in: machine.memory) else { return }

        draw(machine.memory.word(Header.address(Header.drawLighthouse)), answer: answer)
        ground = PaintedGroundReader(.light, points: machine.geometry.projections, memory: machine.memory).read()
        drawing.leaveFaintTrail(restarts: machine.memory.flags.contains(Self.newPictureFlag))
    }

    /// Lets a function begin its packets at the usual place.
    private mutating func draw(_ function: UInt32, arguments: [UInt32] = [], answer: Answer) {
        machine.memory.write(Address.packets, at: Address.packetPointer)
        machine.geometry.forgetProjections()
        call(function, arguments: arguments, answer: answer)
    }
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
        machine.memory.write(Character.usualCollision, at: harry &+ Character.collision)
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

    /// Player_Update: what his state does, his way, and then his clip.
    private mutating func directHarry(answer: Answer) {
        harry = nil
        guard machine.memory.byte(Address.isHarryDirected) != 0, machine.memory.word(Address.worldTime) != 0 else {
            return
        }

        let work = Address.work
        let body = work &+ Work.harry, extra = work &+ Work.harryExtra, bones = work &+ Work.harryBones
        for header in [Header.directHarry, Header.moveHarry] {
            call(machine.memory.word(Header.address(header)), arguments: [body, extra, bones], answer: answer)
        }
        harry = motion(of: body)
        call(Self.moveHarry, arguments: [body, extra, 0, bones], answer: answer)
    }

    /// Nil for a clip in which he only stands.
    private mutating func motion(of model: UInt32) -> HarryMotion? {
        let id = machine.memory.byte(model &+ Character.clip)
        func info(_ id: UInt8) -> UInt32 { Address.harryBaseClips &+ UInt32(id) * ConsoleLayout.Clip.size }

        let link = info(id), next = machine.memory.byte(link &+ ConsoleLayout.Clip.next)
        let isBlending = id & 1 == 0, active = isBlending ? next : id
        guard !Self.idleClips.contains(active) else { return nil }

        let clip = info(active), clipRate = rate(of: clip), blendRate = isBlending ? rate(of: link) : nil
        let memory = machine.memory
        let first = memory.signedHalf(clip &+ ConsoleLayout.Clip.first)
        let last = memory.signedHalf(clip &+ ConsoleLayout.Clip.last)
        // Where the clip will begin, which is its last key if it runs backward.
        let goal = memory.signedHalf(link &+ ConsoleLayout.Clip.last)
        let share = Double(memory.signedHalf(model &+ Character.clipShare)) / 4096
        return HarryMotion(
            clip: HarryClip(
                id: Int(active), keys: min(first, last)...max(first, last),
                rate: clipRate,
                loops: memory.word(clip &+ ConsoleLayout.Clip.player) == Self.loop,
                blendRate: blendRate),
            isHeld: memory.half(model &+ Character.clipFlags) & 1 == 0,
            key: isBlending ? Double(goal) : Double(memory.signedWord(model &+ Character.clipTime)) / 4096,
            share: isBlending ? share : 1)
    }

    /// Keys or shares a second. The clips of a walk have a function there, which looks at his speed.
    private mutating func rate(of clip: UInt32) -> Double {
        let rate = machine.memory.word(clip &+ ConsoleLayout.Clip.rate)
        guard machine.memory.byte(clip &+ ConsoleLayout.Clip.hasOwnRate) != 0 else {
            return Double(Int32(bitPattern: rate)) / 4096
        }

        let own = try? machine.run(rate) { call, _ in MapCode.answer(to: call) }
        return Double(Int32(bitPattern: own ?? 0)) / 4096
    }

    /// Anim_PlayLoop
    private static let loop: UInt32 = 0x8004_457c
}

/// The characters that the map itself moves.
extension MapProgram {
    /// The function of the header for an `e_CharaId`.
    private func mover(of kind: UInt8) -> UInt32 {
        machine.memory.word(Header.address(Header.characters + 4 * Int(kind)))
    }

    /// Game_NpcUpdate
    private mutating func moveActors(answer: Answer) {
        let bones = Address.work &+ Work.characterBones
        actors = machine.memory.actorSlots.compactMap { slot in
            let character = ConsoleMemory.character(in: slot), flags = character &+ Character.clipFlags
            machine.memory.write(machine.memory.half(flags) | Character.runs, at: flags)
            decoder.pose = nil
            decoder.torso = nil
            machine.memory.write(Motions.allBones, at: Self.motions &+ Motions.activeBones)
            decoder.scales = [:]
            let kind = machine.memory.byte(character &+ Character.kind)
            call(mover(of: kind), arguments: [character, Self.motions, bones], answer: answer)
            guard machine.memory.byte(character &+ Character.kind) == kind else { return nil }

            let last = actors.first { $0.slot == slot }
            guard let pose = decoder.pose ?? last?.pose else { return nil }

            let blend = decoder.blends[Int(kind)]
            return ProgramActor(
                slot: slot, character: Int(kind),
                position: machine.memory.vector(at: character &+ Character.x) * [1, -1, -1],
                yaw: machine.memory.signedHalf(character &+ Character.yaw),
                pitch: machine.memory.signedHalf(character &+ Character.pitch),
                roll: machine.memory.signedHalf(character &+ Character.roll),
                health: machine.memory.signedWord(character &+ Character.health),
                isVisible: machine.memory.isVisible(slot), pose: pose, torso: decoder.torso, scales: decoder.scales,
                parts: decoder.meshes[Int(kind)]?.shown, isTransparent: blend?.isTransparent,
                blendMode: blend?.mode ?? machine.memory.blendMode(of: Int(kind)),
                fade: simd_clamp(Float(machine.memory.signedHalf(character &+ Character.fade)) / 4096, 0, 1))
        }
    }
}
