import Foundation

/// The memory of the console, as far as the functions of a map use it. Everything else reads as zero.
struct ConsoleMemory: Sendable {
    /// Where the game keeps its scratchpad.
    private static let fastBase = 0x1f80_0000, fastSize = 0x400
    private static let mainSize = 0x20_0000
    /// The bits that only choose between cached and uncached access.
    private static let segments = 0x1fff_ffff

    private var bytes = [UInt8](repeating: 0, count: mainSize + fastSize)

    /// Nil for an address without memory behind it.
    private static func place(of address: UInt32, size: Int) -> Int? {
        let physical = Int(address) & segments
        if physical + size <= mainSize { return physical }

        let fast = physical - fastBase
        return fast >= 0 && fast + size <= fastSize ? mainSize + fast : nil
    }

    func word(_ address: UInt32) -> UInt32 { read(address) }
    func half(_ address: UInt32) -> UInt16 { read(address) }
    func byte(_ address: UInt32) -> UInt8 { read(address) }

    func signedWord(_ address: UInt32) -> Int { Int(Int32(bitPattern: word(address))) }

    /// The characters up to the first zero.
    func text(at address: UInt32, limit: Int = 64) -> String {
        var letters = [UInt8]()
        while letters.count < limit {
            let letter = byte(address &+ UInt32(letters.count))
            guard letter != 0 else { break }

            letters.append(letter)
        }
        return String(decoding: letters, as: UTF8.self)
    }

    mutating func load(_ data: Data, at address: Int) throws {
        guard let place = Self.place(of: UInt32(truncatingIfNeeded: address), size: data.count) else {
            throw FormatError("A program that does not fit into the console.")
        }

        bytes.replaceSubrange(place..<place + data.count, with: data)
    }

    mutating func write<Value: FixedWidthInteger>(_ value: Value, at address: UInt32) {
        guard let place = Self.place(of: address, size: MemoryLayout<Value>.size) else { return }

        bytes.withUnsafeMutableBytes { $0.storeBytes(of: value.littleEndian, toByteOffset: place, as: Value.self) }
    }

    private func read<Value: FixedWidthInteger>(_ address: UInt32) -> Value {
        guard let place = Self.place(of: address, size: MemoryLayout<Value>.size) else { return 0 }

        return bytes.withUnsafeBytes {
            Value(littleEndian: $0.loadUnaligned(fromByteOffset: place, as: Value.self))
        }
    }
}

/// A debugger, or a test that fails, shows a value with all of its parts. Two million bytes would take it minutes.
extension ConsoleMemory: CustomReflectable {
    var customMirror: Mirror { Mirror(self, children: []) }
}
