import simd

/// Reads the things that a scene draws before the camera of the inventory, and the flat shapes behind them.
struct ThingReader: Sendable {
    private typealias Address = ConsoleLayout.Address
    private typealias Layout = ConsoleLayout.Thing

    /// An object of a file.
    private struct Model {
        let file, part: Int
    }

    /// `POLY_G3` and `POLY_G4`, without the bit that makes a shape mix with the picture.
    private enum Primitive {
        static let triangle: UInt8 = 0x30, square: UInt8 = 0x38, mixing: UInt8 = 0x02
        static let code: UInt32 = 0x07, firstCorner: UInt32 = 0x04, cornerSize: UInt32 = 0x08, point: UInt32 = 0x04
    }

    private(set) var picture = ThingPicture()
    /// The files in the memory of the console, by their addresses.
    private var files = [UInt32: Int]()
    private var models = [Int: Model]()
    private var light = ThingPicture.Light(direction: .zero, color: .zero)

    /// - Parameter projection: How far away the screen is, in pixels.
    mutating func beginPicture(projection: Int) {
        picture.projection = projection
        picture.things = []
        picture.shapes = []
    }

    mutating func load(_ file: Int, at address: UInt32) { files[address] = file }

    /// - Parameter texture: The file of the picture that the things of a scene have.
    mutating func read(_ call: MapCall, texture: Int?, in memory: inout ConsoleMemory) {
        switch call.function {
        case .linkThing:
            models[call.number(1)] = files[call.arguments[0]].map { Model(file: $0, part: call.number(2)) }
        case .placeThing: place(call.arguments[0], in: &memory)
        case .setLight where call.number(0) == 0: light = Self.light(at: call.arguments[1], in: memory)
        case .setAmbientLight: picture.ambient = call.number(0)
        case .drawThing: draw(call.arguments[0], texture: texture, in: memory)
        default: break
        }
    }

    /// The scene has drawn its picture.
    ///
    /// - Returns: Nil for a picture without things.
    mutating func endPicture(in memory: ConsoleMemory) -> ThingPicture? {
        guard !picture.things.isEmpty else { return nil }

        var address = Address.packets
        let end = memory.word(Address.packetPointer)
        while address < end {
            let count: UInt32
            switch memory.byte(address &+ Primitive.code) & ~Primitive.mixing {
            case Primitive.triangle: count = 3
            case Primitive.square: count = 4
            default: return picture
            }

            let first = address &+ Primitive.firstCorner
            picture.shapes.append(
                ThingPicture.Shape(
                    corners: (0..<count).map { Self.corner(at: first &+ $0 * Primitive.cornerSize, in: memory) }))
            address = first &+ count * Primitive.cornerSize
        }
        return picture
    }

    /// GsInitCoordinate2, and the transform that belongs to the thing.
    private func place(_ index: UInt32, in memory: inout ConsoleMemory) {
        let record = Layout.coordinates &+ index &* Layout.coordinateSize
        for axis in 0..<3 as Range<UInt32> { memory.write(UInt32(0), at: record &+ Layout.position &+ 4 * axis) }
        memory.write(Layout.transforms &+ index &* Layout.transformSize, at: record &+ Layout.transform)
    }

    private mutating func draw(_ index: UInt32, texture: Int?, in memory: ConsoleMemory) {
        guard let model = models[Int(index)], let file = texture else { return }

        let texture = ThingPicture.Texture(
            file: file,
            origin: [
                Int(memory.byte(Layout.picture &+ Layout.texelX)), Int(memory.byte(Layout.picture &+ Layout.texelY)),
            ],
            firstRow: memory.signedHalf(Layout.picture &+ Layout.paletteRow))

        let transform = Layout.transforms &+ index &* Layout.transformSize
        let position = Layout.coordinates &+ index &* Layout.coordinateSize &+ Layout.position
        func axes(_ value: (UInt32) -> Int) -> SIMD3<Int> { [value(0), value(1), value(2)] }
        picture.things.append(
            ThingPicture.Thing(
                file: model.file, part: model.part, texture: texture,
                position: axes { memory.signedWord(position &+ 4 * $0) },
                turn: axes { memory.signedHalf(transform &+ Layout.turn &+ 2 * $0) },
                scale: memory.signedWord(transform &+ Layout.scale), light: light))
    }

    private static func light(at address: UInt32, in memory: ConsoleMemory) -> ThingPicture.Light {
        /// The three bytes behind the direction.
        let color: UInt32 = 12
        return ThingPicture.Light(
            direction: [
                memory.signedWord(address), memory.signedWord(address &+ 4), memory.signedWord(address &+ 8),
            ],
            color: Self.color(at: address &+ color, in: memory))
    }

    private static func corner(at address: UInt32, in memory: ConsoleMemory) -> ThingPicture.Shape.Corner {
        let point = address &+ Primitive.point
        return ThingPicture.Shape.Corner(
            point: [memory.signedHalf(point), memory.signedHalf(point &+ 2)], color: color(at: address, in: memory))
    }

    private static func color(at address: UInt32, in memory: ConsoleMemory) -> SIMD3<Int> {
        [Int(memory.byte(address)), Int(memory.byte(address &+ 1)), Int(memory.byte(address &+ 2))]
    }
}
