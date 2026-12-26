import simd

/// Reads what a function of MAP7_S03 was about to draw, in the place of the function, and what scenes do with the
/// whole picture.
///
/// The variables are those of the European disc, with their names in the decompilation.
struct LastRoomReader: Sendable {
    /// Where the map keeps its variables.
    private enum Address {
        /// `D_800F3D58.field_0`: the middle of the room, which the fire counts its places from. Q12
        static let middle: UInt32 = 0x800f_5a14
        /// `D_800F48A8.positionX` and `positionZ`: the same for the lightning.
        static let boltMiddle: UInt32 = 0x800f_5a54
        /// `D_800F3D48`: a pointer to the pictures.
        static let pictures: UInt32 = 0x800f_5a04
        /// `D_800F3DAC`: a pointer to the bolts.
        static let bolts: UInt32 = 0x800f_5ab8
        /// `D_800F3D98`: what func_800DBBA0 counts.
        static let boltTimers: UInt32 = 0x800f_5aa4
        /// `D_800EC680`: the animation of a flame on the ground.
        static let groundFire: Range<UInt32> = 0x800e_e33c..<0x800e_e3a8
        /// `D_800EBC14` and `D_800EC018`: how far the star has turned, and its places.
        static let starAngle: UInt32 = 0x800e_d8d0, stars: UInt32 = 0x800e_dcd4
        /// `FS_BUFFER_1` and `FS_BUFFER_25`: the grids.
        static let grids: UInt32 = 0x801e_2600, embers: UInt32 = 0x8016_7600
        /// `NPC_CHARA(2).model.charaId`
        static let secondBoss: UInt32 = 0x800b_99a0
    }

    /// `s_800F3D48` with its `s_800F3D48_4`
    private enum Picture {
        static let size: UInt32 = 0x50, sprite: UInt32 = 0x00, palette: UInt32 = 0x12, scale: UInt32 = 0x18
        static let position: UInt32 = 0x1c, lean: UInt32 = 0x3c, light: UInt32 = 0x40
        /// A row of the palettes in the number of a palette.
        static let paletteRow = 64
    }

    /// `s_func_800DAD54`
    private enum BoneFlame {
        static let start: UInt32 = 0x801d_6e00, size: UInt32 = 0x2c
        static let scale: UInt32 = 0x08, position: UInt32 = 0x0c, light: UInt32 = 0x1c
    }

    /// `s_800F3DAC`
    private enum Bolt {
        static let count: UInt32 = 30, size: UInt32 = 0x4f8, segments = 29
        static let isAlive: UInt32 = 0x00, tail: UInt32 = 0x1c, head: UInt32 = 0x20, lights: UInt32 = 0x28
        static let rolls: UInt32 = 0xa0, matrices: UInt32 = 0x118, matrixSize: UInt32 = 0x20, width: UInt32 = 0x4d8
        static let timers: UInt32 = 5
        /// Chara_Incubus
        static let secondBoss: UInt8 = 22
    }

    /// `s_800F4B40_1C`
    private enum Cone {
        static let near: UInt32 = 0x00, nearHeight: UInt32 = 0x04, far: UInt32 = 0x08, farHeight: UInt32 = 0x0c
        static let radius: UInt32 = 0x10, brightness: UInt32 = 0x12, limit: UInt32 = 0x14, shrinks: UInt32 = 0x1e
    }

    /// How far a grid lies in the memory of its effect, and what it covers. Its first corner is counted from the middle
    /// of the screen, or from the point that the effect projects there.
    private struct GridLayout {
        let address, levels: UInt32
        let columns, rows, cell: Int
        let corner: SIMD2<Int>
        /// Whether the effect projects its place, into `field_A50` and `field_9FC`.
        var followsPlace = false

        /// `s_func_800D71B0`. Every grid is drawn one cell to the right and down.
        static let embers = Self(
            address: Address.embers, levels: 0x5d, columns: 41, rows: 25, cell: 8, corner: [-156, -92])
        /// `s_func_800D5EC0`
        static let beam = Self(
            address: Address.grids, levels: 0x5d, columns: 41, rows: 61, cell: 4, corner: [-78, -118],
            followsPlace: true)
        /// `s_func_800D68C4`
        static let splash = Self(
            address: Address.grids, levels: 0x65, columns: 49, rows: 49, cell: 2, corner: [-47, -47],
            followsPlace: true)
        /// `field_4` of all three.
        static let place: UInt32 = 4
    }

    /// A `SPRT` that mixes with the picture and the `DR_TPAGE` behind it.
    private enum KeptPicture {
        static let color: UInt32 = 4, page: UInt32 = 24
        static let code: UInt32 = 0x66
        /// `getTPage(2, 1, 320, 256)`: where the scene keeps the picture, and that it is added.
        static let command: UInt32 = 0xe100_0135
        /// A color of a texture that keeps its brightness.
        static let fullColor: Float = 128
    }

    private static let starTurn = 4, starCount = 3
    /// The slots of the flames on the bones come after those of the pictures.
    static let firstBoneSlot = 1000

    private(set) var effects = MapEffects()
    /// Whether a function at work can draw the last picture over the new one. It does not have to do it yet.
    var mayLeaveTrail = false
    /// How the lighthouse leaves its trail, or a scene that dissolves.
    private(set) var trail: Afterimage?
    /// The part of the video memory that the function has emptied.
    private var emptied: UInt32?
    /// Whether a function has changed the mask bit of what the chip draws.
    private var hasMasked = false

    // MARK: - Calls

    mutating func read(_ drawing: LastRoomDrawing, _ call: MapCall, in memory: inout ConsoleMemory) {
        let first = call.arguments[0]
        switch drawing {
        case .picture: addPicture(at: first, frame: call.arguments[1], leans: false, in: memory)
        case .leaningPicture: addPicture(at: first, frame: call.arguments[1], leans: true, in: memory)
        case .boneFlame: addBoneFlame(at: first, frame: call.arguments[1], in: memory)
        case .embers: add(.embers, .embers, in: memory)
        case .beam: add(.beam, .beam, in: memory)
        case .splash: add(.splash, .splash, in: memory)
        case .star: addStar(call.number(0), in: &memory)
        case .halo: addCone(at: first, in: memory)
        case .boltsEnd:
            addBolts(in: memory)
            countBoltTimers(in: &memory)
        case .snow: effects.snows = true
        }
    }

    /// The calls that change where the world is drawn, and how.
    mutating func follow(_ call: MapCall) {
        switch call.function {
        // Whoever draws the last picture has the new one marked first, so that it can shine through the old one. The
        // other users of SetDrawStp begin with a picture that is not marked.
        case .drawMode:
            if !hasMasked { effects.leavesTrail = call.arguments[1] != 0 }
            hasMasked = true
        case .clearImage: emptied = call.arguments[0]
        // func_800D0608 of MAP3_S02 and func_800D1910 of MAP4_S04 empty a buffer beside the screen for every picture,
        // draw the world there, and lay it on the screen four times.
        case .setDrawArea where call.arguments[1] == emptied: effects.isSoft = true
        // func_800DE1FC of MAP7_S02 empties it only once, and later draws one picture there.
        case .setDrawArea where emptied == nil: effects.keepsPicture = true
        default: break
        }
    }

    /// func_800D2364 darkens the last picture. With the flag of a new scene it lays the new one over itself instead.
    mutating func leaveFaintTrail(restarts: Bool) { trail = restarts ? .restarts : .fades }

    /// Step 6 of func_800DE1FC in MAP7_S02 begins its packets with the picture that it has kept. It is added to what
    /// the same share has been taken from.
    mutating func readDissolve(in memory: ConsoleMemory) {
        let sprite = ConsoleLayout.Address.packets, color = memory.word(sprite &+ KeptPicture.color)
        guard effects.leavesTrail, color >> 24 == KeptPicture.code,
            memory.word(sprite &+ KeptPicture.page) == KeptPicture.command
        else { return }

        trail = .dissolves(Float(color & 0xff) / KeptPicture.fullColor)
    }

    // MARK: - Pictures

    private mutating func addPicture(at entry: UInt32, frame: UInt32, leans: Bool, in memory: ConsoleMemory) {
        guard let frame = LightningSprite.Frame(at: frame, in: memory) else { return }

        effects.pictures.append(
            MapEffects.Picture(
                slot: Int((entry &- memory.word(Address.pictures)) / Picture.size),
                position: Self.place(at: entry &+ Picture.position, in: memory), frame: frame,
                size: memory.signedWord(entry &+ Picture.scale), light: memory.signedWord(entry &+ Picture.light),
                palette: leans ? 0 : Int(memory.half(entry &+ Picture.palette)) / Picture.paletteRow,
                lean: leans ? memory.signedWord(entry &+ Picture.lean) : nil,
                isGroundFire: Address.groundFire.contains(memory.word(entry &+ Picture.sprite))))
    }

    private mutating func addBoneFlame(at entry: UInt32, frame: UInt32, in memory: ConsoleMemory) {
        guard let frame = LightningSprite.Frame(at: frame, in: memory) else { return }

        effects.pictures.append(
            MapEffects.Picture(
                slot: Self.firstBoneSlot + Int((entry &- BoneFlame.start) / BoneFlame.size),
                position: Self.place(at: entry &+ BoneFlame.position, in: memory), frame: frame,
                size: memory.signedWord(entry &+ BoneFlame.scale), light: memory.signedWord(entry &+ BoneFlame.light),
                palette: 0, lean: nil, isGroundFire: false))
    }

    /// Q12 on the map.
    private static func place(at address: UInt32, in memory: ConsoleMemory) -> SIMD3<Int> {
        words(at: address, in: memory) &+ words(at: Address.middle, in: memory)
    }

    // MARK: - Light

    private mutating func add(_ look: MapEffects.Grid.Look, _ layout: GridLayout, in memory: ConsoleMemory) {
        let levels = (0..<layout.columns * layout.rows).map {
            memory.byte(layout.address &+ layout.levels &+ UInt32($0))
        }
        effects.grids.append(
            MapEffects.Grid(
                look: look, levels: levels, columns: layout.columns, rows: layout.rows, corner: layout.corner,
                cell: layout.cell, place: Self.words(at: layout.address &+ GridLayout.place, in: memory),
                followsPlace: layout.followsPlace))
    }

    /// It turns every time that it is drawn, func_800D8454.
    private mutating func addStar(_ index: Int, in memory: inout ConsoleMemory) {
        guard index < Self.starCount else { return }

        let angle = memory.signedWord(Address.starAngle)
        effects.stars.append(
            MapEffects.Star(place: Self.words(at: Address.stars &+ 16 * UInt32(index), in: memory), angle: angle))
        memory.write(UInt32(truncatingIfNeeded: angle + Self.starTurn), at: Address.starAngle)
    }

    private mutating func addCone(at cone: UInt32, in memory: ConsoleMemory) {
        let radius = memory.signedHalf(cone &+ Cone.radius), limit = memory.signedHalf(cone &+ Cone.limit)
        let brightness = memory.signedHalf(cone &+ Cone.brightness)
        guard radius != 0, brightness != 0, limit != 0 else { return }

        func end(_ pointer: UInt32, _ height: UInt32) -> SIMD3<Int> {
            Self.words(at: memory.word(cone &+ pointer), in: memory)
                &+ [0, memory.signedWord(cone &+ height), 0]
        }
        effects.halo.append(
            MapEffects.Cone(
                near: end(Cone.near, Cone.nearHeight), far: end(Cone.far, Cone.farHeight), radius: radius,
                brightness: brightness, limit: limit, shrinks: memory.half(cone &+ Cone.shrinks) != 0))
    }

    // MARK: - Lightning

    /// func_800DBD94 has faded them already.
    private mutating func addBolts(in memory: ConsoleMemory) {
        effects.boltPalette = memory.byte(Address.secondBoss) == Bolt.secondBoss ? 0 : 1
        let middle =
            SIMD3(
                memory.signedWord(Address.boltMiddle), 0, memory.signedWord(Address.boltMiddle &+ 4)) &>> 4
        let start = memory.word(Address.bolts)
        for index in 0..<Bolt.count {
            let bolt = start &+ index &* Bolt.size
            let tail = memory.signedWord(bolt &+ Bolt.tail)
            let head = min(memory.signedWord(bolt &+ Bolt.head), Bolt.segments)
            guard memory.word(bolt &+ Bolt.isAlive) != 0, tail >= 0, head > tail + 1 else { continue }

            let segments = (tail..<head).map { segment(UInt32($0), of: bolt, around: middle, in: memory) }
            effects.bolts.append(
                MapEffects.Bolt(segments: segments, tail: tail, width: memory.signedWord(bolt &+ Bolt.width)))
        }
    }

    private func segment(
        _ index: UInt32, of bolt: UInt32, around middle: SIMD3<Int>, in memory: ConsoleMemory
    ) -> MapEffects.Bolt.Segment {
        let matrix = bolt &+ Bolt.matrices &+ index &* Bolt.matrixSize
        func row(_ row: UInt32) -> SIMD3<Int> {
            let start = matrix &+ 6 &* row
            return [memory.signedHalf(start), memory.signedHalf(start &+ 2), memory.signedHalf(start &+ 4)]
        }
        let place = Self.words(at: matrix &+ ConsoleLayout.View.matrixOffset, in: memory)
        return MapEffects.Bolt.Segment(
            bone: CombatBone(x: row(0), y: row(1), z: row(2), offset: place &+ middle),
            roll: memory.signedWord(bolt &+ Bolt.rolls &+ 4 &* index),
            light: Int(memory.byte(bolt &+ Bolt.lights &+ 4 &* index)))
    }

    /// func_800DBBA0
    private func countBoltTimers(in memory: inout ConsoleMemory) {
        let elapsed = memory.word(ConsoleLayout.Address.worldTime)
        for index in 0..<Bolt.timers {
            let timer = Address.boltTimers &+ 4 &* index
            memory.write(memory.word(timer) &+ elapsed, at: timer)
        }
    }

    /// Three words of a `VECTOR`.
    private static func words(at address: UInt32, in memory: ConsoleMemory) -> SIMD3<Int> {
        [memory.signedWord(address), memory.signedWord(address &+ 4), memory.signedWord(address &+ 8)]
    }
}

extension LightningSprite.Frame {
    /// `s_800F3D48_0_0` in the memory of the map.
    fileprivate init?(at address: UInt32, in memory: ConsoleMemory) {
        let values = (0..<8).map { memory.signedHalf(address &+ 2 * UInt32($0)) }
        guard let sheet = LightningSheets.Sheet(page: values[4]) else { return nil }

        self.init(
            sheet: sheet, origin: [values[0], values[1]], size: [values[2], values[3]], anchor: [values[6], values[7]],
            rest: 0)
    }
}
