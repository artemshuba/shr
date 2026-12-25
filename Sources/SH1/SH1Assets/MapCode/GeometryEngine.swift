/// The coprocessor of the console that turns and projects points: as much of it as the functions of a map and their
/// matrices use. It sets no error flags, which none of them reads.
struct GeometryEngine: Sendable {
    /// An instruction that no function here is known to use.
    struct Unknown: Error {}

    /// A point that a function has projected.
    struct Projection: Sendable, Equatable {
        /// As the function gave it, before the matrix.
        let point: SIMD3<Int>
        /// On the screen, with the origin in the middle.
        let place: SIMD2<Int>
        /// The way along the view.
        let depth: Int
    }

    /// The registers by their numbers in the instructions. Those of the points hold two halves each.
    private enum Data {
        static let points = 0, color = 6, mean = 7, zero = 8, one = 9
        static let screen = 12, lastScreen = 14, nextScreen = 15, depths = 16, lastDepth = 19
        static let colors = 20, lastColor = 22, sums = 24
        static let zeroCount = 30, zeroCountResult = 31
    }

    private enum Control {
        static let rotation = 0, move = 5, middle = 24, distance = 26, distanceSlope = 27, distanceStart = 28
        /// How many registers a matrix with its vector takes.
        static let matrixSize = 8, matrixLength = 5
    }

    /// The numbers of the instructions, in their lowest six bits.
    private enum Operation {
        static let projectOne: UInt32 = 0x01, transform: UInt32 = 0x12, square: UInt32 = 0x28
        static let averageThree: UInt32 = 0x2d, averageFour: UInt32 = 0x2e, projectThree: UInt32 = 0x30
        static let scale: UInt32 = 0x3d, scaleAndAdd: UInt32 = 0x3e
    }

    private static let registerCount = 32
    /// The largest quotient of the division, just below two.
    private static let largestQuotient = 0x1ffff
    private static let screenRange = -1024...1023, depthRange = 0...0xffff

    private var data = [Int32](repeating: 0, count: registerCount)
    private var control = [Int32](repeating: 0, count: registerCount)
    /// Everything projected since the last ``forgetProjections()``, in this order.
    private(set) var projections = [Projection]()

    mutating func forgetProjections() { projections.removeAll(keepingCapacity: true) }

    // MARK: - Registers

    func data(_ index: Int) -> UInt32 {
        switch index {
        case Data.nextScreen: UInt32(bitPattern: data[Data.lastScreen])
        case Data.zeroCountResult: Self.leadingBits(data[Data.zeroCount])
        default: UInt32(bitPattern: data[index])
        }
    }

    mutating func write(_ value: UInt32, toData index: Int) {
        let value = Int32(bitPattern: value)
        switch index {
        // The two halves of a point, of which the third part stands alone.
        case 1, 3, 5, Data.zero...Data.zero + 3: data[index] = Int32(Int16(truncatingIfNeeded: value))
        case Data.mean, Data.depths...Data.lastDepth: data[index] = value & 0xffff
        case Data.nextScreen: push(screen: value)
        case Data.zeroCountResult: break
        default: data[index] = value
        }
    }

    /// SetGeomScreen
    ///
    /// - Parameter distance: How far away the screen is, in pixels.
    mutating func setScreen(distance: Int) { control[Control.distance] = Int32(distance) }

    func control(_ index: Int) -> UInt32 { UInt32(bitPattern: control[index]) }

    mutating func write(_ value: UInt32, toControl index: Int) {
        let value = Int32(bitPattern: value)
        switch index {
        case 4, 12, 20, Control.distance, Control.distanceSlope, 29, 30:
            control[index] = Int32(Int16(truncatingIfNeeded: value))
        default: control[index] = value
        }
    }

    /// How many bits at the top are the same.
    private static func leadingBits(_ value: Int32) -> UInt32 {
        UInt32((value < 0 ? ~value : value).leadingZeroBitCount)
    }

    private mutating func push(screen: Int32) {
        data[Data.screen] = data[Data.screen + 1]
        data[Data.screen + 1] = data[Data.lastScreen]
        data[Data.lastScreen] = screen
    }

    private mutating func push(depth: Int) {
        for index in Data.depths..<Data.lastDepth { data[index] = data[index + 1] }
        data[Data.lastDepth] = Int32(depth)
    }

    private func point(_ index: Int) -> SIMD3<Int> {
        guard index < 3 else { return halves(at: Data.one) }

        let pair = data[Data.points + 2 * index]
        return [Self.low(pair), Self.high(pair), Int(data[Data.points + 2 * index + 1])]
    }

    private func halves(at index: Int) -> SIMD3<Int> {
        [Int(data[index]), Int(data[index + 1]), Int(data[index + 2])]
    }

    private static func low(_ pair: Int32) -> Int { Int(Int16(truncatingIfNeeded: pair)) }
    private static func high(_ pair: Int32) -> Int { Int(pair >> 16) }

    // MARK: - Instructions

    mutating func run(_ instruction: UInt32) throws {
        let shift = instruction >> 19 & 1 == 0 ? 0 : 12, keepsPositive = instruction >> 10 & 1 != 0
        switch instruction & 63 {
        case Operation.projectOne: project(point(0), shift: shift, keepsPositive: keepsPositive, isLast: true)
        case Operation.projectThree:
            for index in 0..<3 {
                project(point(index), shift: shift, keepsPositive: keepsPositive, isLast: index == 2)
            }
        case Operation.transform: transform(instruction, shift: shift, keepsPositive: keepsPositive)
        case Operation.square:
            let vector = halves(at: Data.one)
            store(vector &* vector, shift: shift, keepsPositive: keepsPositive)
        case Operation.scale:
            store(halves(at: Data.one) &* Int(data[Data.zero]), shift: shift, keepsPositive: keepsPositive)
        case Operation.scaleAndAdd:
            let last = halves(at: Data.sums + 1) &<< SIMD3(repeating: shift)
            store(last &+ halves(at: Data.one) &* Int(data[Data.zero]), shift: shift, keepsPositive: keepsPositive)
        case Operation.averageThree: average(from: Data.depths + 1, scale: Int(control[29]))
        case Operation.averageFour: average(from: Data.depths, scale: Int(control[30]))
        default: throw Unknown()
        }
    }

    private func turned(_ point: SIMD3<Int>, by matrix: Int, moved: SIMD3<Int>) -> SIMD3<Int> {
        let first = matrix * Control.matrixSize
        // Nine halves in a row, two to a register.
        func part(_ index: Int) -> Int {
            let pair = control[first + index / 2]
            return index & 1 == 0 ? Self.low(pair) : Self.high(pair)
        }
        func row(_ index: Int) -> Int {
            let start = 3 * index
            return moved[index] << 12 + part(start) * point.x + part(start + 1) * point.y + part(start + 2) * point.z
        }
        return [row(0), row(1), row(2)]
    }

    private func move(_ matrix: Int) -> SIMD3<Int> {
        let first = matrix * Control.matrixSize + Control.move
        return [Int(control[first]), Int(control[first + 1]), Int(control[first + 2])]
    }

    private mutating func store(_ sums: SIMD3<Int>, shift: Int, keepsPositive: Bool) {
        for index in 0..<3 {
            let value = sums[index] >> shift
            data[Data.sums + 1 + index] = Int32(truncatingIfNeeded: value)
            data[Data.one + index] = Int32(min(max(value, keepsPositive ? 0 : -0x8000), 0x7fff))
        }
    }

    private mutating func transform(_ instruction: UInt32, shift: Int, keepsPositive: Bool) {
        let matrix = Int(instruction >> 17 & 3), vector = Int(instruction >> 15 & 3)
        let addition = Int(instruction >> 13 & 3)
        // The third addition does not work on the chip, and the fourth is none.
        let moved = addition < 2 ? move(addition) : .zero
        store(turned(point(vector), by: min(matrix, 2), moved: moved), shift: shift, keepsPositive: keepsPositive)
    }

    private mutating func project(_ point: SIMD3<Int>, shift: Int, keepsPositive: Bool, isLast: Bool) {
        let sums = turned(point, by: 0, moved: move(0))
        store(sums, shift: shift, keepsPositive: keepsPositive)
        let depth = min(max(sums.z >> 12, Self.depthRange.lowerBound), Self.depthRange.upperBound)
        push(depth: depth)

        let quotient = quotient(Int(UInt16(truncatingIfNeeded: control[Control.distance])), depth)
        func onScreen(_ axis: Int) -> Int {
            let value = (quotient * Int(data[Data.one + axis]) + Int(control[Control.middle + axis])) >> 16
            return min(max(value, Self.screenRange.lowerBound), Self.screenRange.upperBound)
        }
        let place = SIMD2(onScreen(0), onScreen(1))
        push(screen: Int32(truncatingIfNeeded: place.y << 16 | place.x & 0xffff))
        projections.append(Projection(point: point, place: place, depth: depth))
        guard isLast else { return }

        let dimming = quotient * Int(control[Control.distanceSlope]) + Int(control[Control.distanceStart])
        data[Data.sums] = Int32(truncatingIfNeeded: dimming)
        data[Data.zero] = Int32(min(max(dimming >> 12, 0), 0x1000))
    }

    private mutating func average(from first: Int, scale: Int) {
        let sum = (first...Data.lastDepth).reduce(0) { $0 + Int(data[$1]) } * scale
        data[Data.sums] = Int32(truncatingIfNeeded: sum)
        data[Data.mean] = Int32(min(max(sum >> 12, Self.depthRange.lowerBound), Self.depthRange.upperBound))
    }

    /// The division of the chip, Q16. It looks up a first guess and refines it once, so its last bits are its own.
    private func quotient(_ distance: Int, _ depth: Int) -> Int {
        guard distance < depth * 2 else { return Self.largestQuotient }

        let shift = UInt16(depth).leadingZeroBitCount
        let dividend = distance << shift, divisor = depth << shift
        let index = (divisor - 0x7fc0) >> 7
        let guess = max(0, (0x40000 / (index + 0x100) + 1) / 2 - 0x101) + 0x101
        let step = (0x200_0080 - divisor * guess) >> 8
        let refined = (0x80 + step * guess) >> 8
        return min(Self.largestQuotient, (dividend * refined + 0x8000) >> 16)
    }
}
