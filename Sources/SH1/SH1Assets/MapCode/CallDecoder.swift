/// Reads the calls of a running map. It remembers what earlier ones have prepared.
struct CallDecoder: Sendable {
    private typealias Work = ConsoleLayout.Work

    /// What a function gets back.
    enum Reply {
        /// Known without the game.
        case answer(UInt32)
        case request(ProgramRequest)

        static let nothing = Self.answer(0), done = Self.answer(1)
    }

    /// `e_PrimitiveType` and the range of a variable by which the light changes.
    private struct Progress {
        let address: UInt32
        let start, end: Int
    }

    /// `SfxFlag_NoDistAtten` and `SfxFlag_UpdateAttribs`
    private static let staysLoud = 2, adjusts = 4
    /// Q12 units of an angle that make a turn.
    private static let turn: Float = 4096
    /// `s_CollisionSurface.floorType`
    private static let floorKind: UInt32 = 8

    /// `silentYesSelection`, which holds for one question.
    private static let answerFlags = ConsoleLayout.Address.work &+ Work.answerFlags

    /// The models that the map has named, by the addresses of their records.
    var names = [UInt32: String]()
    /// The floor under Harry's feet.
    var floor = 0
    /// The files behind the pictures in the memory of the screen, by the addresses of their records.
    private var files = [UInt32: Int]()
    private var progress: Progress?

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

    mutating func decode(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        switch call.function {
        case .message:
            .request(.message(call.number(0), isSilent: memory.word(Self.answerFlags) & Work.silentAnswer != 0))
        case .readPicture, .drawPicture, .drawFlatPicture, .blendPictures, .drawPaperMap, .drawMarks, .drawHarryOnMap,
            .drawFrames:
            decodePicture(call, in: &memory)
        case .areFilesLoaded: .done
        case .turnItem: .request(.closeUp(item: call.number(0) & 0xff))
        case .addItem: .request(.give(item: call.number(0) & 0xff, count: call.number(1)))
        case .itemRemove: .request(.use(item: call.number(0) & 0xff))
        case .showWeapon: .request(.showWeapon(true))
        case .hideWeapon: .request(.showWeapon(false))
        case .keepAutosave: .request(.keepAutosave)
        case .cameraEye: .request(.eye(Self.place(at: call.arguments[0], in: memory), cuts: Self.flag(call, 2)))
        case .cameraTarget:
            .request(
                .target(
                    Self.place(at: call.arguments[0], in: memory),
                    limits: Self.limits(at: call.arguments[1], in: memory), cuts: Self.flag(call, 2)))
        case .releaseCamera: .request(.releaseCamera(cuts: Self.flag(call, 0)))
        case .soundCall, .plainSound, .adjustSound, .stopSound, .soundBalance, .placedSound, .stepSound,
            .adjustPlacedSound:
            decodeSound(call, in: memory)
        case .rumble, .shake, .shakeWithStrength, .shakeForLanding, .shakeHard, .shakeOnce: Self.shake(call)
        case .flashlightOn: .request(.flashlight(true))
        case .flashlightOff: .request(.flashlight(false))
        case .lightPresets: change(call, to: nil)
        case .lightChange:
            change(call, to: Progress(address: call.arguments[3], start: call.number(4), end: call.number(5)))
        case .surfacesOn: .request(.surfaces(on: call.number(0) & 0xffff, off: 0))
        case .surfacesOff: .request(.surfaces(on: 0, off: call.number(0) & 0xffff))
        case .floorSurface:
            leaveFloor(at: call.arguments[0], in: &memory)
        case .spawnFlags, .spawnPosition:
            leaveEnemy(call, in: &memory)
        default: .answer(MapCode.answer(to: call))
        }
    }

    // MARK: - Pictures

    private mutating func decodePicture(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        switch call.function {
        case .readPicture:
            files[call.arguments[2]] = call.number(0)
            return .nothing
        case .drawPicture, .drawFlatPicture:
            guard let file = files[call.arguments[0]] else { return .nothing }

            let light = Int(memory.byte(ConsoleLayout.Address.pictureLight))
            // The next picture is as bright as its file, unless the function dims that one too.
            memory.write(UInt8(128), at: ConsoleLayout.Address.pictureLight)
            return .request(.picture(file: file, light: light))
        case .blendPictures:
            guard let next = files[call.arguments[0]], let last = files[call.arguments[1]] else { return .nothing }

            return .request(.blend(file: next, over: last, share: Self.half(call, 2)))
        case .drawPaperMap:
            guard let file = files[Self.paperMap] else { return .nothing }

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
        case .stepSound: return .request(.step(id, volume: call.number(2), pitch: Self.byte(call, 3)))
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

    private func leaveFloor(at surface: UInt32, in memory: inout ConsoleMemory) -> Reply {
        memory.write(UInt8(truncatingIfNeeded: floor), at: surface &+ Self.floorKind)
        return .nothing
    }

    private func leaveEnemy(_ call: MapCall, in memory: inout ConsoleMemory) -> Reply {
        MapCode.changeEnemies(call, memory: &memory)
        return .nothing
    }

    /// `max_ang_spd_x` and `max_ang_spd_y` of `VC_WATCH_MV_PARAM`.
    private static func limits(at pointer: UInt32, in memory: ConsoleMemory) -> SIMD2<Float> {
        SIMD2(Float(memory.signedHalf(pointer &+ 8)), Float(memory.signedHalf(pointer &+ 10))) / turn
    }

    /// On the axes of the renderer.
    private static func place(at pointer: UInt32, in memory: ConsoleMemory) -> SIMD3<Float> {
        memory.vector(at: pointer) * [1, -1, -1]
    }

    private static func flag(_ call: MapCall, _ index: Int) -> Bool { call.number(index) & 0xff != 0 }

    private static func half(_ call: MapCall, _ index: Int) -> Int {
        Int(Int16(truncatingIfNeeded: call.number(index)))
    }

    private static func byte(_ call: MapCall, _ index: Int) -> Int { Int(Int8(truncatingIfNeeded: call.number(index))) }
}
