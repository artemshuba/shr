import Foundation

/// The processor of the console, just enough of it to run one function of a map.
///
/// The function runs until it returns. A call that leaves the code given to the machine does not run: it is handed to an
/// observer, whose answer the function gets instead. So little of the main program has to work here.
struct MapMachine {
    /// How a function ends that did not return on its own.
    struct Failure: Error {}

    private enum Register {
        static let answer = 2, firstArgument = 4, argumentCount = 4, stack = 29, link = 31
    }

    /// The return address of the outermost function. Nothing is there.
    private static let end: UInt32 = 0xdead_0000
    private static let stackTop: UInt32 = 0x801f_fe00
    /// Where the arguments after the fourth begin on the stack.
    private static let stackArguments: UInt32 = 16
    /// More than any of them needs. The longest one smooths the light of the lighthouse, a picture of 256 by 256 dots,
    /// six times over with some four million each. Functions that wait for the hardware would never end.
    private static let instructionLimit = 50_000_000

    var memory: ConsoleMemory
    /// The addresses of everything that runs here.
    private let code: [Range<UInt32>]
    /// The part of ``code`` that the last instruction came from. The next one is nearly always there too.
    private var home: Range<UInt32>
    private var registers = [UInt32](repeating: 0, count: 32)
    private var high: UInt32 = 0, low: UInt32 = 0
    /// The coprocessor for points and matrices. It keeps what one function leaves there for the next.
    var geometry = GeometryEngine()
    private var next: UInt32 = 0

    /// - Parameter code: The addresses of the map and of those functions of the main program that run with it.
    init(memory: ConsoleMemory, code: [Range<UInt32>]) {
        self.memory = memory
        self.code = code
        home = code.first ?? 0..<0
    }

    /// - Parameter observe: Gets every call to the outside and returns its answer.
    @discardableResult
    mutating func run(
        _ function: UInt32, arguments: [UInt32] = [],
        observe: (MapCall, inout ConsoleMemory) -> UInt32
    ) throws -> UInt32 {
        registers = [UInt32](repeating: 0, count: 32)
        registers[Register.stack] = Self.stackTop
        registers[Register.link] = Self.end
        for (index, argument) in arguments.enumerated() { registers[Register.firstArgument + index] = argument }

        var address = function
        next = address &+ 4
        for _ in 0..<Self.instructionLimit {
            if address == Self.end { return registers[Register.answer] }

            if runs(address) {
                let following = next
                next = following &+ 4
                try step(memory.word(address), at: address)
                registers[0] = 0
                address = following
            } else {
                registers[Register.answer] = observe(call(to: address), &memory)
                address = registers[Register.link]
                next = address &+ 4
            }
        }
        throw Failure()
    }

    private mutating func runs(_ address: UInt32) -> Bool {
        if home.contains(address) { return true }
        guard let other = code.first(where: { $0.contains(address) }) else { return false }

        home = other
        return true
    }

    private func call(to address: UInt32) -> MapCall {
        let arguments = (0..<MapCall.argumentCount).map { index in
            guard index >= Register.argumentCount else { return registers[Register.firstArgument + index] }

            let place = Self.stackArguments + 4 * UInt32(index - Register.argumentCount)
            return memory.word(registers[Register.stack] &+ place)
        }
        return MapCall(address: address, arguments: arguments)
    }
}

/// The instructions. The numbers are those of the MIPS I manual.
extension MapMachine {
    private mutating func step(_ instruction: UInt32, at address: UInt32) throws {
        let code = instruction >> 26
        let source = Int(instruction >> 21 & 31), target = Int(instruction >> 16 & 31)
        let half = instruction & 0xffff
        let offset = UInt32(bitPattern: Int32(Int16(truncatingIfNeeded: half)))
        let jump = address &+ 4 &+ (offset << 2)
        let a = registers[source], b = registers[target]
        let signed = Int32(bitPattern: a)

        switch code {
        case 0: try register(instruction, a, b, at: address)
        case 1:
            if target & 16 != 0 { registers[Register.link] = address &+ 8 }
            if (signed >= 0) == (target & 1 != 0) { next = jump }
        case 2, 3:
            if code == 3 { registers[Register.link] = address &+ 8 }
            next = address & 0xf000_0000 | (instruction & 0x3ff_ffff) << 2
        case 4: if a == b { next = jump }
        case 5: if a != b { next = jump }
        case 6: if signed <= 0 { next = jump }
        case 7: if signed > 0 { next = jump }
        case 8, 9: registers[target] = a &+ offset
        case 10: registers[target] = signed < Int32(bitPattern: offset) ? 1 : 0
        case 11: registers[target] = a < offset ? 1 : 0
        case 12: registers[target] = a & half
        case 13: registers[target] = a | half
        case 14: registers[target] = a ^ half
        case 15: registers[target] = half << 16
        // The coprocessor for the interrupts and the memory. Nothing here interrupts.
        case 16: break
        case 18: try coprocess(instruction, target)
        case 50: geometry.write(memory.word(a &+ offset), toData: target)
        case 58: memory.write(geometry.data(target), at: a &+ offset)
        default: try transfer(code, target, at: a &+ offset)
        }
    }

    /// The instructions of the ``geometry``.
    private mutating func coprocess(_ instruction: UInt32, _ target: Int) throws {
        let index = Int(instruction >> 11 & 31)
        guard instruction >> 25 & 1 == 0 else { return try geometry.run(instruction) }

        switch instruction >> 21 & 31 {
        case 0: registers[target] = geometry.data(index)
        case 2: registers[target] = geometry.control(index)
        case 4: geometry.write(registers[target], toData: index)
        case 6: geometry.write(registers[target], toControl: index)
        default: throw Failure()
        }
    }

    /// The instructions that load and store.
    private mutating func transfer(_ code: UInt32, _ target: Int, at address: UInt32) throws {
        let value = registers[target], shift = 8 * (address & 3), word = address & ~3

        switch code {
        case 32: registers[target] = UInt32(bitPattern: Int32(Int8(bitPattern: memory.byte(address))))
        case 33: registers[target] = UInt32(bitPattern: Int32(Int16(bitPattern: memory.half(address))))
        case 34:
            let kept: UInt32 = (1 << (24 - shift)) - 1
            registers[target] = memory.word(word) << (24 - shift) | value & kept
        case 35: registers[target] = memory.word(address)
        case 36: registers[target] = UInt32(memory.byte(address))
        case 37: registers[target] = UInt32(memory.half(address))
        case 38: registers[target] = memory.word(word) >> shift | value & ~(UInt32.max >> shift)
        case 40: memory.write(UInt8(truncatingIfNeeded: value), at: address)
        case 41: memory.write(UInt16(truncatingIfNeeded: value), at: address)
        case 42:
            let kept = memory.word(word) & ~(UInt32.max >> (24 - shift))
            memory.write(kept | value >> (24 - shift), at: word)
        case 43: memory.write(value, at: address)
        case 46:
            let kept: UInt32 = (1 << shift) - 1
            memory.write(value << shift | memory.word(word) & kept, at: word)
        default: throw Failure()
        }
    }

    /// The instructions that work on two registers.
    private mutating func register(_ instruction: UInt32, _ a: UInt32, _ b: UInt32, at address: UInt32) throws {
        let result = Int(instruction >> 11 & 31), shift = instruction >> 6 & 31
        let signedA = Int32(bitPattern: a), signedB = Int32(bitPattern: b)

        switch instruction & 63 {
        case 0: registers[result] = b << shift
        case 2: registers[result] = b >> shift
        case 3: registers[result] = UInt32(bitPattern: signedB >> Int32(shift))
        case 4: registers[result] = b << (a & 31)
        case 6: registers[result] = b >> (a & 31)
        case 7: registers[result] = UInt32(bitPattern: signedB >> Int32(a & 31))
        case 8: next = a
        case 9:
            registers[result] = address &+ 8
            next = a
        // Traps to the debugger, such as the compiler's check for a division by zero.
        case 12, 13: break
        case 16: registers[result] = high
        case 17: high = a
        case 18: registers[result] = low
        case 19: low = a
        case 24: store(UInt64(bitPattern: Int64(signedA) * Int64(signedB)))
        case 25: store(UInt64(a) * UInt64(b))
        // The processor does not stop at a division by zero. It leaves the number as the rest.
        case 26 where b == 0:
            low = signedA < 0 ? 1 : .max
            high = a
        case 27 where b == 0:
            low = .max
            high = a
        case 26:
            low = UInt32(bitPattern: signedA.dividedReportingOverflow(by: signedB).partialValue)
            high = UInt32(bitPattern: signedA.remainderReportingOverflow(dividingBy: signedB).partialValue)
        case 27:
            low = a / b
            high = a % b
        case 32, 33: registers[result] = a &+ b
        case 34, 35: registers[result] = a &- b
        case 36: registers[result] = a & b
        case 37: registers[result] = a | b
        case 38: registers[result] = a ^ b
        case 39: registers[result] = ~(a | b)
        case 42: registers[result] = signedA < signedB ? 1 : 0
        case 43: registers[result] = a < b ? 1 : 0
        default: throw Failure()
        }
    }

    private mutating func store(_ product: UInt64) {
        low = UInt32(truncatingIfNeeded: product)
        high = UInt32(truncatingIfNeeded: product >> 32)
    }
}
