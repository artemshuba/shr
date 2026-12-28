import Foundation
import simd

/// Reads the calls of a running map. It remembers what earlier ones have prepared.
struct CallDecoder: Sendable {
    typealias Floor = (SIMD2<Float>) -> ProgramFloor
    private typealias Work = ConsoleLayout.Work
    private typealias Motions = ConsoleLayout.Motions

    /// What a function gets back.
    enum Reply {
        /// Known without the game.
        case answer(UInt32)
        case request(ProgramRequest)
        /// The game does it, and the answer is known without it.
        case both(ProgramRequest, UInt32)

        static let nothing = Self.answer(0), done = Self.answer(1)
    }

    /// `e_PrimitiveType` and the range of a variable by which the light changes.
    private struct Progress {
        let address: UInt32
        let start, end: Int
    }

    /// `SfxFlag_NoDistAtten` and `SfxFlag_UpdateAttribs`
    private static let staysLoud = 2, adjusts = 4
    /// Q12 seconds that the console reads a picture of the whole screen, about 30 vertical blanks in PCSX-Redux.
    private static let pictureReadingTime = 2458
    /// `s_CollisionSurface.slopeGradientX`, `.slopeGradientZ` and `.floorType`
    private static let floorSlope: (x: UInt32, z: UInt32) = (4, 6), floorKind: UInt32 = 8
    /// The surface in `s_CollisionResult`.
    private static let wallSurface: UInt32 = 12
    /// The last `e_InventoryItemId` that is none.
    private static let noItem = 0xff
    /// What a function hears if all particles are taken.
    private static let noParticle = UInt32.max
    /// The command of the chip that chooses a texture page and how the shapes mix, and the bits that it takes.
    private static let pageCommand: UInt32 = 0xe100_0000, pageBits: UInt32 = 0x9ff
    /// The first word of a `DR_STP` or a `DR_MODE`, with two more after it.
    private static let drawModeTag: UInt32 = 2 << 24
    /// The color of a corner that keeps that of its texture.
    private static let plainColor: UInt8 = 128
    /// NO_VALUE of Combat_AttackPerform
    private static let noHit = UInt32.max
    /// The kinds of a hit that func_8005F6B0 draws without anybody whom the blood goes with.
    private static let bleeding = 8, pouring = 9
    /// `g_NpcBoneCoords` of MAP7_S03, which func_800E9260 gives to the third character of a scene.
    private static let victimBones: UInt32 = 0x800f_5d94
    /// The first page belongs to the system of the console, and nothing reads what a function leaves there.
    private static let spareMemory: UInt32 = 0x8000_0000
    /// Everything that the console has.
    private static let mostFilled: UInt32 = 0x20_0000

    private typealias Fade = ConsoleLayout.Fade

    /// `silentYesSelection`, which holds for one question.
    private static let answerFlags = ConsoleLayout.Address.work &+ Work.answerFlags

    /// The models that the map has named, by the addresses of their records.
    var names = [UInt32: String]()
    var bones = [Int: BonePlace]()
    /// The bones of the characters that the map moves, by their `e_CharaId`.
    var actorBones = [Int: [BonePlace]]()
    var victimBones = [BonePlace]()
    var isCameraSteady = true
    /// The light of the world in this picture. Nil where nothing knows it.
    var light: LightEnvironment?
    /// The last pose that a character has got, and the last one for the upper half of its body alone.
    var pose, torso: ProgramActor.Pose?
    /// How large it has made its bones, by their numbers.
    var scales = [Int: SIMD3<Float>]()
    /// The parts of the characters, by their `e_CharaId`.
    private(set) var meshes = [Int: MeshChoice]()
    /// How the characters let what is behind them through, by their `e_CharaId`.
    private(set) var blends = [Int: BlendChoice]()
    /// The characters that a scene has loaded, by the addresses of their first bones.
    private(set) var boneOwners = [UInt32: Int]()
    /// Those whom the scene has brought for SHR.
    var guests = [SceneEnemy]()
    /// Reads a file of the disc by its number.
    private let file: @Sendable (Int) -> Data?
    /// Where the bones of a character rest in the space of their parents, in Q8 metres, by its `e_CharaId`.
    private let skeletons: [Int: [SIMD3<Int>]]
    /// The files behind the pictures in the memory of the screen, by the addresses of their records.
    private(set) var pictures = [UInt32: Int]()
    /// Q12 seconds that the console would still need for the last picture of the disc.
    private var readingTime = 0
    private var progress: Progress?
    private var things = ThingReader()

    init(skeletons: [Int: [SIMD3<Int>]], file: @escaping @Sendable (Int) -> Data?) {
        self.skeletons = skeletons
        self.file = file
    }

    /// A question is over, and the next one sounds again.
    static func endQuestion(in memory: inout ConsoleMemory) {
        memory.write(memory.word(answerFlags) & ~Work.silentAnswer, at: answerFlags)
    }

    /// Nil once the light has gone over.
    func lightShare(in memory: ConsoleMemory) -> Float? {
        guard let progress, progress.end != progress.start else { return nil }

        let way = memory.signedWord(progress.address) - progress.start
        let share = Float(way) / Float(progress.end - progress.start)
        return min(max(share, 0), 1)
    }

    /// - Parameter elapsed: Q12 seconds since the last picture.
    mutating func beginPicture(projection: Int, elapsed: Int) {
        readingTime = max(0, readingTime - elapsed)
        things.beginPicture(projection: projection)
    }

    /// - Returns: Nil for a picture without things.
    mutating func endPicture(in memory: ConsoleMemory) -> ThingPicture? { things.endPicture(in: memory) }

    /// - Parameter floor: The floor at a place on the map.
    mutating func decode(_ call: MapCall, in memory: inout ConsoleMemory, floor: Floor) -> Reply {
        switch call.function {
        case .message:
            .request(
                .message(
                    call.number(0), isSilent: memory.word(Self.answerFlags) & Work.silentAnswer != 0,
                    isVoiced: memory.word(ConsoleLayout.Address.work &+ Work.pictureFlags) & Work.voicedMessage != 0))
        case .readPicture, .drawPicture, .drawFlatPicture, .blendPictures, .drawPaperMap, .drawMarks, .drawHarryOnMap,
            .drawFrames:
            decodePicture(call, in: &memory)
        case .linkThing, .placeThing, .setLight, .setAmbientLight, .drawThing:
            readThing(call, in: &memory)
        case .drawCursor: .request(.cursor(at: [Self.half(call, 0), Self.half(call, 1)]))
        case .areFilesLoaded: .answer(hasLoaded(in: memory) ? 1 : 0)
        case .isFileLoaded, .loadCharacters: .done
        case .loadCharacter: reload(call.number(1), bones: call.arguments[2], in: &memory)
        case .readModel: reload(call.number(0), bones: 0, in: &memory)
        case .loadFile: load(call.number(0), at: call.arguments[1], in: &memory)
        case .turnItem: .request(.closeUp(item: call.number(0) & 0xff))
        case .addItem: .request(.give(item: call.number(0) & 0xff, count: call.number(1)))
        case .itemRemove: .request(.use(item: call.number(0) & 0xff))
        case .showWeapon: .request(.showWeapon(true))
        case .hideWeapon: .request(.showWeapon(false))
        case .holdItem: .request(.hold(item: (0..<Self.noItem).contains(call.number(0)) ? call.number(0) : nil))
        case .holdWeapon: .request(.hold(item: nil))
        case .keepAutosave: .request(.keepAutosave)
        case .cameraEye, .cameraTarget, .releaseCamera, .projection, .lookFromBone, .lookFromHead,
            .isCameraSteady:
            decodeCamera(call, in: memory)
        case .audioState: .request(.voiceState)
        case .loadVoice: .request(.prepareVoice(call.number(0) & 0xffff))
        case .musicState: .request(.isMusicFading)
        case .isOtherSong: .request(.isOtherSong(call.number(0)))
        case .setSong: .request(.song(call.number(0)))
        case .soundCall, .plainSound, .adjustSound, .stopSound, .soundBalance, .placedSound, .stepSound,
            .adjustPlacedSound:
            decodeSound(call, in: memory)
        case .rumble, .shake, .shakeWithStrength, .shakeForLanding, .shakeHard, .shakeOnce: Self.shake(call)
        case .flashlightOn: .request(.flashlight(true))
        case .flashlightOff: .request(.flashlight(false))
        case .showFlare: .request(.flare(true))
        case .hideFlare: .request(.flare(false))
        case .lightPresets: change(call, to: nil)
        case .lightChange:
            change(call, to: Progress(address: call.arguments[3], start: call.number(4), end: call.number(5)))
        case .lightColor:
            leavePlainColor(at: call.arguments[0], in: &memory)
        case .worldColor: leaveWorldColor(call, in: &memory)
        case .lampShare: .request(.lampLevel(at: Self.place(call.arguments)))
        case .surfacesOn: .request(.surfaces(on: call.number(0) & 0xffff, off: 0))
        case .surfacesOff: .request(.surfaces(on: 0, off: call.number(0) & 0xffff))
        case .floorSurface:
            leave(floor(Self.point(call.arguments[1], call.arguments[2])), at: call.arguments[0], in: &memory)
        case .walls: letPass(call, in: &memory, floor: floor)
        case .spawnFlags, .spawnPosition: leaveEnemy(call, in: &memory)
        case .spawn: bring(call, in: &memory, floor: floor)
        case .removeCharacter: remove(call.arguments[0], in: &memory)
        case .moveBones: keepPose(call, in: memory)
        case .scaleBone: keepScale(call)
        case .attack: .answer(Self.noHit)
        case .shownParts: .answer(Self.spareMemory)
        case .swapMesh: swapMesh(call)
        case .seeThrough, .mixModel: blend(call)
        case .boneMatrix: leaveBone(call, in: &memory)
        case .compareText: .answer(Self.compareText(call, in: memory))
        case .clearMemory: fill(call.arguments[0], with: 0, count: call.arguments[1], in: &memory)
        case .fillMemory:
            fill(
                call.arguments[0], with: UInt8(truncatingIfNeeded: call.arguments[1]), count: call.arguments[2],
                in: &memory)
        case .newParticle: .answer(Self.addParticle(call, in: &memory))
        case .drawMode:
            markDrawMode(at: call.arguments[0], in: &memory)
        case .setDrawMode: setBlendMode(call, in: &memory)
        case .addPrimitive: link(call, in: &memory)
        case .spillBlood: spill(call, in: memory)
        case .splashBlood:
            .request(
                .pool(
                    at: Self.place(at: call.arguments[0], in: memory), size: Self.half(call, 1), kind: call.number(2),
                    isGrown: call.number(3) != 0))
        case .clearParticles: clearParticles(in: &memory)
        case .beginCredits: .request(.prepareCredits(ending: call.number(0)))
        case .playCredits: .request(.startCredits)
        case .endCredits: endCredits(in: &memory)
        default: .answer(MapCode.answer(to: call))
        }
    }

    /// Particle_FreeSlotGet. SHR shows only some of them, and the others hear that there is no room.
    private static func addParticle(_ call: MapCall, in memory: inout ConsoleMemory) -> UInt32 {
        let table = ParticleTable(in: memory)
        guard let kind = ParticleTable.Kind(rawValue: UInt8(truncatingIfNeeded: call.number(0))),
            let slot = table.freeSlot(in: memory)
        else { return noParticle }

        memory.write(kind.rawValue, at: table.row(slot) &+ ConsoleLayout.Particle.kind)
        memory.write(UInt32(slot + 1), at: ConsoleLayout.Particle.next)
        return UInt32(slot)
    }

    /// The renderer knows the light of the lamp. A color that it can multiply takes its place.
    private func leavePlainColor(at color: UInt32, in memory: inout ConsoleMemory) -> Reply {
        for channel in 0..<UInt32(3) { memory.write(Self.plainColor, at: color &+ channel) }
        return .nothing
    }

    /// The first color is what the fog adds, which nothing asks for: every shard only adds its own light.
    private func leaveWorldColor(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        let depth = Float(call.number(3)) / 4096
        let color = light?.color(at: depth) ?? SIMD3(repeating: Float(Self.plainColor))
        for channel in 0..<3 {
            memory.write(
                UInt8(min(max(color[channel], 0), 255)), at: call.arguments[1] &+ UInt32(channel))
        }
        return .nothing
    }

    private func clearParticles(in memory: inout ConsoleMemory) -> Reply {
        ParticleTable.stop(in: &memory)
        return .request(.clearBlood)
    }

    /// SetDrawStp gives the packet its length, by which the next one is found.
    private func markDrawMode(at packet: UInt32, in memory: inout ConsoleMemory) -> Reply {
        memory.write(Self.drawModeTag, at: packet)
        return .nothing
    }

    /// SetDrawMode. Only how the shapes mix matters here.
    private func setBlendMode(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        memory.write(Self.drawModeTag, at: call.arguments[0])
        memory.write(Self.pageCommand | call.arguments[3] & Self.pageBits, at: call.arguments[0] &+ 4)
        return .nothing
    }

    private func link(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        DrawingTable.link(call.arguments[1], to: call.arguments[0], in: &memory)
        return .nothing
    }

    /// func_8005F6B0
    private func spill(_ call: MapCall, in memory: ConsoleMemory) -> Reply {
        let size = call.number(2), place = Self.place(at: call.arguments[1], in: memory)
        guard size != Self.bleeding && size != Self.pouring else {
            return .request(.spill(at: place, isLiquid: size == Self.pouring))
        }

        let victim = call.arguments[0]
        return .request(
            .bleed(
                at: place, body: Self.place(at: victim &+ ConsoleLayout.Character.x, in: memory), size: size,
                kind: call.number(3),
                sprays: memory.byte(victim &+ ConsoleLayout.Character.kind) != ConsoleLayout.Character.mumbler))
    }

    // MARK: - The end of the game

    /// func_801E2FC0 hides the picture behind white, unless the scene has already hidden it.
    private func endCredits(in memory: inout ConsoleMemory) -> Reply {
        let fade = memory.word(ConsoleLayout.Address.fade), isWhite = fade & Fade.white != 0
        switch fade & Fade.states {
        case Fade.hidden: return .request(.showCredits(isWhite: isWhite))
        case Fade.hides: return .answer(0)
        default:
            memory.write(Fade.hides.lowerBound | Fade.white, at: ConsoleLayout.Address.fade)
            memory.write(Fade.second, at: ConsoleLayout.Address.fadeSpeed)
            return .answer(0)
        }
    }

    // MARK: - Pictures

    private mutating func decodePicture(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        switch call.function {
        case .readPicture:
            pictures[call.arguments[2]] = call.number(0)
            readingTime = Self.pictureReadingTime
            return .nothing
        case .drawPicture, .drawFlatPicture:
            guard let file = pictures[call.arguments[0]] else { return .nothing }

            let light = Int(memory.byte(ConsoleLayout.Address.pictureLight))
            // The next picture is as bright as its file, unless the function dims that one too.
            memory.write(UInt8(128), at: ConsoleLayout.Address.pictureLight)
            return .request(.picture(file: file, light: light))
        case .blendPictures:
            guard let next = pictures[call.arguments[0]], let last = pictures[call.arguments[1]] else {
                return .nothing
            }

            return .request(.blend(file: next, over: last, share: Self.half(call, 2)))
        case .drawPaperMap:
            guard let file = pictures[Self.paperMap] else { return .nothing }

            return .request(.paperMap(file: file, Self.view(call, from: 0)))
        case .drawMarks:
            let mark = Mark(rawValue: call.number(0))
            return .request(
                .marks(
                    map: call.number(1), flag: mark == .one ? call.number(2) : nil,
                    shade: mark == .one ? call.number(3) : Self.fullInk, Self.view(call, from: 4)))
        case .drawHarryOnMap: return .request(.harryOnMap(map: call.number(0), Self.view(call, from: 1)))
        default:
            func pair(_ index: Int) -> SIMD2<Int> { [Self.half(call, index), Self.half(call, index + 1)] }
            return .request(
                .frames(
                    progress: Self.half(call, 0), from: ProgramRequest.Box(origin: pair(1), size: pair(3)),
                    to: ProgramRequest.Box(origin: pair(5), size: pair(7))))
        }
    }

    /// What the first argument of the function that draws marks chooses.
    private enum Mark: Int {
        case all = 1, one
    }

    /// `g_PaperMapImg`
    private static let paperMap: UInt32 = 0x800a_8bf8
    private static let fullInk = 128

    private static func view(_ call: MapCall, from index: Int) -> ProgramRequest.MapView {
        ProgramRequest.MapView(
            scroll: [half(call, index), half(call, index + 1)], scale: call.number(index + 2) & 0xffff)
    }

    private mutating func readThing(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        things.read(call, texture: pictures[ConsoleLayout.Thing.picture], in: &memory)
        return .nothing
    }

    // MARK: - Camera

    private func decodeCamera(_ call: MapCall, in memory: ConsoleMemory) -> Reply {
        switch call.function {
        case .cameraEye:
            return .request(
                .eye(
                    Self.place(at: call.arguments[0], in: memory),
                    limits: Self.moveLimits(at: call.arguments[1], in: memory), cuts: Self.flag(call, 2)))
        case .cameraTarget:
            return .request(
                .target(
                    Self.place(at: call.arguments[0], in: memory),
                    limits: Self.turnLimits(at: call.arguments[1], in: memory), cuts: Self.flag(call, 2)))
        case .releaseCamera: return .request(.releaseCamera(cuts: Self.flag(call, 0)))
        case .projection: return .request(.projection(Self.half(call, 0)))
        case .isCameraSteady: return .answer(isCameraSteady ? 1 : 0)
        case .lookFromHead: return lookFromHead()
        default:
            guard let bone = bones[Self.bone(at: call.arguments[0])] else { return .nothing }

            // Vc_SetLookAtMatFromBoneCoord
            let turn = (0..<3).map { Int32(memory.signedHalf(call.arguments[1] &+ 2 * UInt32($0))) }
            let object = PlacedObject(model: "", position: .zero, turn: SIMD3(turn))
            let flip = simd_float3x3(diagonal: [1, -1, -1])
            return .request(
                .lookFromBone(
                    Self.place(at: call.arguments[2], in: memory),
                    axes: flip * bone.axes * object.transform.basis * flip))
        }
    }

    /// The call of vwSetCoordRefAndEntou in vcSetDataToVwSystem: the camera hangs on `HarryBone_Head`, a metre behind a
    /// point in front of his face, which it looks at.
    private func lookFromHead() -> Reply {
        /// The number of the bone. The rest is in the space of the head: metres with Y down.
        let head = 2, point = SIMD3<Float>(0, -0.05, 0.3), rise: Float = -0.2, distance: Float = 1
        guard let bone = bones[head] else { return .nothing }

        let pitch = simd_quatf(angle: -atan2(-rise, distance), axis: [1, 0, 0])
        let place = bone.position + bone.axes * (point + [0, rise, -distance])
        let flip = simd_float3x3(diagonal: [1, -1, -1])
        return .request(
            .lookFromBone(place * [1, -1, -1], axes: flip * bone.axes * simd_float3x3(pitch) * flip))
    }

    // MARK: - Sounds

    private func decodeSound(_ call: MapCall, in memory: ConsoleMemory) -> Reply {
        let id = call.number(0) & 0xffff
        switch call.function {
        case .soundCall: return .request(.call(id))
        case .plainSound:
            return .request(.plainSound(id, balance: Self.byte(call, 1), attenuation: call.number(2) & 0xff))
        case .adjustSound:
            return .request(
                .adjustSound(
                    id, balance: Self.byte(call, 1), attenuation: call.number(2) & 0xff, pitch: Self.byte(call, 3)))
        case .stopSound: return .request(.stopSound(id))
        case .soundBalance: return .request(.balance(of: Self.place(at: call.arguments[0], in: memory)))
        case .stepSound:
            let place = Self.place(at: call.arguments[1], in: memory)
            return .request(.step(id, at: place, volume: call.number(2), pitch: Self.byte(call, 3)))
        case .placedSound:
            let place = Self.place(at: call.arguments[1], in: memory), flags = call.number(3)
            guard flags & Self.adjusts == 0 else {
                return .request(.adjustPlacedSound(id, at: place, volume: call.number(2), range: .infinity, pitch: 0))
            }

            return .request(.sound(id, at: place, volume: call.number(2), fades: flags & Self.staysLoud == 0))
        default:
            return .request(
                .adjustPlacedSound(
                    id, at: Self.place(at: call.arguments[1], in: memory), volume: call.number(2),
                    range: Float(call.number(3)) / 4096, pitch: Self.byte(call, 4)))
        }
    }

    // MARK: - Vibration

    /// `e_VibScriptIdx`
    private enum Script { static let rumble = 9, stumble = 19 }

    private static let usualStrength = 128, firmStrength = 160, highStrength = 224

    private static func shake(_ call: MapCall) -> Reply {
        let (script, strength) =
            switch call.function {
            case .shake: (call.number(0), usualStrength)
            case .shakeWithStrength: (call.number(0), call.number(1) & 0xff)
            case .shakeForLanding: (Script.stumble, firmStrength)
            case .shakeHard: (Script.rumble, highStrength)
            case .shakeOnce: (Script.rumble, firmStrength)
            default: (Script.rumble, call.number(0) & 0xff)
            }
        return .request(.shake(script: script, strength: strength))
    }

    // MARK: - The rest

    private mutating func change(_ call: MapCall, to progress: Progress?) -> Reply {
        self.progress = progress
        let numbers = SIMD2(call.number(0), call.number(1))
        return .request(progress == nil ? .lights(numbers) : .lightChange(numbers))
    }

    private func leave(_ floor: ProgramFloor, at surface: UInt32, in memory: inout ConsoleMemory) -> Reply {
        memory.write(UInt32(bitPattern: Int32(floor.height)), at: surface)
        memory.write(UInt16(truncatingIfNeeded: floor.slope.x), at: surface &+ Self.floorSlope.x)
        memory.write(UInt16(truncatingIfNeeded: floor.slope.y), at: surface &+ Self.floorSlope.z)
        memory.write(UInt8(truncatingIfNeeded: floor.kind), at: surface &+ Self.floorKind)
        return .nothing
    }

    /// Collision_WallDetect. The ways of the scenes lead past the walls. Somebody whom nothing holds back has only his own
    /// height for a floor: Collision_DefaultResultSet.
    private func letPass(_ call: MapCall, in memory: inout ConsoleMemory, floor: Floor) -> Reply {
        for axis in 0..<3 as Range<UInt32> {
            memory.write(memory.word(call.arguments[1] &+ 4 * axis), at: call.arguments[0] &+ 4 * axis)
        }

        let character = call.arguments[2]
        func goal(_ axis: UInt32, _ place: UInt32) -> UInt32 {
            memory.word(character &+ place) &+ memory.word(call.arguments[1] &+ axis)
        }

        let surface = call.arguments[0] &+ Self.wallSurface
        let collision = memory.byte(character &+ ConsoleLayout.Character.collision)
        guard collision & ConsoleLayout.Character.collisionMask != ConsoleLayout.Character.passes else {
            let height = memory.signedWord(character &+ ConsoleLayout.Character.y)
            return leave(ProgramFloor(height: height, kind: 0), at: surface, in: &memory)
        }

        let point = Self.point(goal(0, ConsoleLayout.Character.x), goal(8, ConsoleLayout.Character.z))
        return leave(floor(point), at: surface, in: &memory)
    }

    /// Fs_QueueChunksLoad. SHR has every file at once. But a scene that reads a picture while the screen goes black
    /// goes on from the black screen, because the console reads for longer than that.
    private func hasLoaded(in memory: ConsoleMemory) -> Bool {
        let isCovering = Fade.hides.contains(memory.word(ConsoleLayout.Address.fade) & Fade.states)
        return !isCovering || readingTime == 0
    }

    /// Fs_QueueStartRead, which SHR does not keep anybody waiting for.
    private mutating func load(_ number: Int, at address: UInt32, in memory: inout ConsoleMemory) -> Reply {
        things.load(number, at: address)
        if let data = file(number) { try? memory.load(data, at: Int(address)) }
        return address == ConsoleLayout.Address.harryKeys ? .request(.heroKeys(file: number)) : .nothing
    }

    private func fill(
        _ address: UInt32, with byte: UInt8, count: UInt32, in memory: inout ConsoleMemory
    ) -> Reply {
        for offset in 0..<min(count, Self.mostFilled) { memory.write(byte, at: address &+ offset) }
        return .answer(address)
    }

    /// strncmp
    private static func compareText(_ call: MapCall, in memory: ConsoleMemory) -> UInt32 {
        for index in 0..<call.arguments[2] {
            let left = memory.byte(call.arguments[0] &+ index), right = memory.byte(call.arguments[1] &+ index)
            if left != right { return UInt32(bitPattern: Int32(left) - Int32(right)) }
            if left == 0 { break }
        }
        return 0
    }

    private func leaveEnemy(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        MapCode.changeEnemies(call, memory: &memory)
        return .nothing
    }

    // MARK: - Characters

    /// Chara_Spawn. SHR brings an enemy that it moves itself.
    private mutating func bring(_ call: MapCall, in memory: inout ConsoleMemory, floor: Floor) -> Reply {
        guard let kind = UInt8(exactly: call.arguments[0]), ConsoleMemory.isActor(kind) else {
            return bringGuest(call, in: &memory, floor: floor)
        }
        guard let slot = memory.freeSlot(besides: guests) else { return .answer(UInt32(Work.enemyCount)) }

        let height = floor(Self.point(call.arguments[2], call.arguments[3])).height
        memory.bring(
            kind, to: slot, at: [call.arguments[2], call.arguments[3]], floor: UInt32(bitPattern: Int32(height)),
            yaw: UInt16(truncatingIfNeeded: call.arguments[4]), start: UInt8(truncatingIfNeeded: call.arguments[5]))
        return .answer(UInt32(slot))
    }

    /// The scene hears where the enemy is in the memory, and can write to it there.
    private mutating func bringGuest(_ call: MapCall, in memory: inout ConsoleMemory, floor: Floor) -> Reply {
        let spawn = EnemySpawn(
            row: call.number(1), character: call.number(0),
            position: SIMD2(Float(call.number(2)), -Float(call.number(3))) / 4096,
            yaw: Float(call.number(4)) * .pi / 2048, start: call.number(5), difficulty: 0)
        guard let slot = memory.freeSlot(besides: guests) else {
            return .both(.spawn(spawn), UInt32(Work.enemyCount))
        }

        memory.bring(
            ConsoleLayout.Character.anyEnemy, to: slot, at: [call.arguments[2], call.arguments[3]],
            floor: UInt32(bitPattern: Int32(floor(Self.point(call.arguments[2], call.arguments[3])).height)),
            yaw: UInt16(truncatingIfNeeded: call.arguments[4]), start: UInt8(truncatingIfNeeded: call.arguments[5]),
            row: spawn.row)
        memory.write(
            ConsoleLayout.Character.hasBegun,
            at: ConsoleMemory.character(in: slot) &+ ConsoleLayout.Character.control)
        guests.append(SceneEnemy(slot: slot, row: spawn.row, character: spawn.character))
        return .both(.spawn(spawn), UInt32(slot))
    }

    /// Chara_ModelCharaIdClear
    private func remove(_ character: UInt32, in memory: inout ConsoleMemory) -> Reply {
        if character != 0 { memory.write(UInt8(0), at: character &+ ConsoleLayout.Character.kind) }
        return .nothing
    }

    /// Anim_BonesUpdate
    private mutating func keepPose(_ call: MapCall, in memory: ConsoleMemory) -> Reply {
        let part = ProgramActor.Pose(
            from: call.number(2), to: call.number(3), share: simd_clamp(Float(call.number(4)) / 4096, 0, 1))
        let bones = memory.word(call.arguments[0] &+ Motions.activeBones)
        if bones != Motions.allBones, bones & Motions.chest != 0 { torso = part } else { pose = part }
        return .nothing
    }

    /// Chara_ModelBoneScaleSet: the small larvae of MAP4_S03 and the rays of the Flauros.
    private mutating func keepScale(_ call: MapCall) -> Reply {
        scales[call.number(1)] = SIMD3(Float(call.number(2)), Float(call.number(3)), Float(call.number(4))) / 4096
        return .nothing
    }

    /// WorldGfx_CharaMeshSwap. SHR closes Harry's hands itself.
    private mutating func swapMesh(_ call: MapCall) -> Reply {
        choose(call.number(1), for: call.number(0))
        return .nothing
    }

    /// What the last call for this character chose, when SHR has run its fight.
    ///
    /// - Parameter choice: The number of WorldGfx_CharaMeshSwap.
    mutating func choose(_ choice: Int, for character: Int) {
        guard var mesh = meshes[character] ?? MeshChoice(character: character) else { return }

        mesh.change(choice)
        meshes[character] = mesh
    }

    /// WorldGfx_CharaModelTransparentSet and WorldGfx_CharaModelMaterialSet
    private mutating func blend(_ call: MapCall) -> Reply {
        let character = call.number(0)
        if call.function == .seeThrough {
            blends[character, default: BlendChoice()].isTransparent = Self.flag(call, 1)
        } else {
            blends[character, default: BlendChoice()].mode = BlendMode(rawValue: call.number(1))
        }
        return .nothing
    }

    /// WorldGfx_CharaLoad: the model and its picture come as they are on the disc. Anim_BonesInit lets the bones rest.
    ///
    /// - Parameter address: Where the bones go. Zero for the place that the game itself picks.
    private mutating func reload(_ character: Int, bones address: UInt32, in memory: inout ConsoleMemory) -> Reply {
        blends[character] = nil
        guard address != 0, let skeleton = skeletons[character] else { return .done }

        boneOwners[address] = character
        actorBones[character] = nil
        for (index, place) in skeleton.enumerated() {
            let bone = address &+ UInt32(index) * Work.boneSize &+ Work.boneOffset
            for axis in 0..<3 {
                memory.write(UInt32(truncatingIfNeeded: place[axis]), at: bone &+ 4 * UInt32(axis))
            }
        }
        return .done
    }

    /// Vw_CoordHierarchyMatrixCompute
    private func leaveBone(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        let address = call.arguments[0]
        let bone = victimBone(at: address) ?? actorBone(at: address) ?? bones[Self.bone(at: address)]
        memory.write(
            matrix: bone?.axes ?? matrix_identity_float3x3, offset: bone?.position ?? .zero, at: call.arguments[1])
        return .nothing
    }

    private func actorBone(at address: UInt32) -> BonePlace? {
        guard let first = boneOwners.keys.filter({ $0 <= address }).max(), let owner = boneOwners[first],
            let bones = actorBones[owner]
        else { return nil }

        let index = Int((address - first) / Work.boneSize)
        return bones.indices.contains(index) ? bones[index] : nil
    }

    private func victimBone(at address: UInt32) -> BonePlace? {
        guard address >= Self.victimBones else { return nil }

        let index = Int((address - Self.victimBones) / Work.boneSize)
        return victimBones.indices.contains(index) ? victimBones[index] : nil
    }

    /// Which bone of Harry a `GsCOORDINATE2` is.
    private static func bone(at address: UInt32) -> Int {
        let first = ConsoleLayout.Address.work &+ Work.harryBones
        return address < first ? -1 : Int((address - first) / Work.boneSize)
    }

    // MARK: - Arguments

    /// `VC_CAM_MV_PARAM`: two accelerations and two speeds.
    private static func moveLimits(at pointer: UInt32, in memory: ConsoleMemory) -> CameraLimits.Move {
        guard pointer != 0 else { return CameraLimits.Move() }

        func number(_ index: UInt32) -> Float { Float(memory.signedWord(pointer &+ 4 * index)) / 4096 }
        return CameraLimits.Move(
            ground: CameraLimits.Axis(acceleration: number(0), speed: number(2)),
            rise: CameraLimits.Axis(acceleration: number(1), speed: number(3)))
    }

    /// `VC_WATCH_MV_PARAM`: two accelerations, and two speeds of half their size.
    private static func turnLimits(at pointer: UInt32, in memory: ConsoleMemory) -> CameraLimits.Turn {
        guard pointer != 0 else { return CameraLimits.Turn() }

        func axis(_ index: UInt32) -> CameraLimits.Axis {
            CameraLimits.Axis(
                acceleration: Float(memory.signedWord(pointer &+ 4 * index)) / 4096,
                speed: Float(memory.signedHalf(pointer &+ 8 &+ 2 * index)) / 4096)
        }
        return CameraLimits.Turn(tilt: axis(0), pan: axis(1))
    }

    /// On the axes of the renderer.
    private static func place(at pointer: UInt32, in memory: ConsoleMemory) -> SIMD3<Float> {
        memory.vector(at: pointer) * [1, -1, -1]
    }

    /// A place that a call names by its three coordinates, Q12.
    private static func place(_ arguments: [UInt32]) -> SIMD3<Float> {
        func metres(_ index: Int) -> Float { Float(Int32(bitPattern: arguments[index])) / 4096 }
        return [metres(0), -metres(1), -metres(2)]
    }

    /// A place on the map by its X and Z, Q12.
    private static func point(_ x: UInt32, _ z: UInt32) -> SIMD2<Float> {
        [Float(Int32(bitPattern: x)), -Float(Int32(bitPattern: z))] / 4096
    }

    private static func flag(_ call: MapCall, _ index: Int) -> Bool { call.number(index) & 0xff != 0 }

    private static func half(_ call: MapCall, _ index: Int) -> Int {
        Int(Int16(truncatingIfNeeded: call.number(index)))
    }

    private static func byte(_ call: MapCall, _ index: Int) -> Int { Int(Int8(truncatingIfNeeded: call.number(index))) }
}
