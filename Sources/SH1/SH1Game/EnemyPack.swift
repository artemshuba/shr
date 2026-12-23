/// State that the slots of one encounter share.
struct EnemyPack: Sendable {
    /// A Creeper's signal and the Q12 point it came from.
    struct Call {
        let signal: CreeperControl.Signal
        let origin: SIMD3<Int>
    }

    /// Creepers that still have to answer a call, a counter in MAP5_S00.
    var pendingReplies = 0
    private var call: Call?

    mutating func send(_ call: Call) {
        self.call = call
    }

    mutating func takeCall() -> Call? {
        defer { call = nil }
        return call
    }
}
