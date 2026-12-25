/// A hole that the larva starts to make, up out of the floor or down into it. func_800D344C
struct TwinfeelerDig: Equatable, Sendable {
    enum Way: Sendable { case up, down }

    let way: Way
    /// Where it is then, native Q12.
    let point: SIMD3<Int>
}
