/// How much blood a hit of a size draws, func_8005F6B0.
struct BloodBurst {
    /// How many drops fly.
    let drops: Int
    /// How many fall to the ground and leave stains.
    let stains: Int

    /// The sizes of the original that some attack has.
    init(size: Int, random: inout CombatRandom) {
        drops = size > 4 ? 5 : min(3, size)
        stains =
            switch size {
            case ...1: 0
            case 2: 1
            case 3: 1 + (random.rand16(.blood) & 1)
            case 4: 1 + (random.rand16(.blood) & 3)
            default: 2 + (random.rand16(.blood) & 7)
            }
    }
}
