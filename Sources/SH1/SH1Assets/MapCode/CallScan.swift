/// Which functions of the main program a function of a map can reach, read from its instructions.
struct CallScan {
    private enum Code {
        static let special: UInt32 = 0, relative: UInt32 = 1, jump: UInt32 = 2, call: UInt32 = 3
        static let branches: ClosedRange<UInt32> = 4...7
        /// The lower bits of a ``special`` instruction that jumps to a register, which returns from most functions.
        static let jumpToRegister: UInt32 = 8, link: UInt32 = 31
    }

    /// Far more than any function takes, in bytes.
    private static let longest: UInt32 = 0x6000
    /// How far the code behind a table of jumps goes on at least, in bytes.
    private static let tableReach: UInt32 = 0x40

    private let memory: ConsoleMemory
    private let code: [Range<UInt32>]
    private var seen = Set<UInt32>()
    /// The addresses outside the code.
    private(set) var calls = Set<UInt32>()

    /// - Parameter code: What runs instead of being called. The scan follows it.
    init(of function: UInt32, in memory: ConsoleMemory, code: [Range<UInt32>]) {
        self.memory = memory
        self.code = code
        var waiting = [function]
        while let next = waiting.popLast() {
            guard seen.insert(next).inserted else { continue }

            for target in targets(of: next) {
                if code.contains(where: { $0.contains(target) }) {
                    waiting.append(target)
                } else {
                    calls.insert(target)
                }
            }
        }
    }

    /// What one function calls. It ends at the first return that no jump leads past.
    private func targets(of function: UInt32) -> [UInt32] {
        var address = function, farthest = function, targets = [UInt32]()
        while address - function < Self.longest {
            let instruction = memory.word(address)
            switch instruction >> 26 {
            case Code.call: targets.append(Self.target(of: instruction, at: address))
            case Code.jump:
                let target = Self.target(of: instruction, at: address)
                if target > function, target - function < Self.longest { farthest = max(farthest, target) }
            case Code.relative, Code.branches:
                let offset = UInt32(bitPattern: Int32(Int16(truncatingIfNeeded: instruction))) << 2
                farthest = max(farthest, address &+ 4 &+ offset)
            case Code.special where instruction & 63 == Code.jumpToRegister:
                if instruction >> 21 & 31 != Code.link {
                    farthest = max(farthest, address + Self.tableReach)
                } else if address + 8 > farthest {
                    return targets
                }
            default: break
            }
            address += 4
        }
        return targets
    }

    private static func target(of instruction: UInt32, at address: UInt32) -> UInt32 {
        address & 0xf000_0000 | (instruction & 0x3ff_ffff) << 2
    }
}
