/// A call from a function of a map into the main program.
struct MapCall: Sendable, Equatable {
    /// As many as the longest call that SHR reads has.
    static let argumentCount = 6

    let address: UInt32
    /// The words in the registers and on the stack. A function with fewer parameters leaves chance values behind.
    let arguments: [UInt32]

    var function: SharedFunction? { SharedFunction(rawValue: address) }

    func number(_ index: Int) -> Int { Int(Int32(bitPattern: arguments[index])) }
}
