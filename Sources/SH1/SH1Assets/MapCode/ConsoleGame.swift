import Foundation

/// The game in the memory of the console, as its functions expect it.
extension ConsoleMemory {
    private typealias Address = ConsoleLayout.Address
    private typealias Savegame = ConsoleLayout.Savegame

    /// The event flags that are set.
    var flags: Set<Int> {
        var flags = Set<Int>()
        for index in 0..<Savegame.flagWords {
            let word = word(Address.savegame &+ Savegame.flags &+ 4 * UInt32(index))
            for bit in 0..<32 where word >> UInt32(bit) & 1 != 0 { flags.insert(index * 32 + bit) }
        }
        return flags
    }

    /// What Harry has and has done, but not what the functions keep for themselves.
    mutating func write(_ situation: MapSituation, health: UInt32 = Savegame.fullHealth) {
        let save = Address.savegame
        write(save, at: Address.savegamePointer)
        write(situation.items)
        write(situation.flags)
        write(health, at: save &+ Savegame.health)
        write(
            UInt32(bitPattern: Int32(situation.difficulty)) << Savegame.difficultyShift, at: save &+ Savegame.difficulty
        )

        let harry = Address.work &+ ConsoleLayout.Work.harry, place = Self.fixed(situation.position)
        write(place.x, at: harry &+ ConsoleLayout.Character.x)
        write(place.y, at: harry &+ ConsoleLayout.Character.z)
    }

    mutating func write(map: Int, room: Int) {
        write(UInt8(truncatingIfNeeded: map), at: Address.savegame &+ Savegame.map)
        write(UInt8(truncatingIfNeeded: room), at: Address.savegame &+ Savegame.room)
    }

    /// - Parameter enemies: One word for each map.
    mutating func write(enemies: [UInt32]) {
        for (map, bits) in enemies.enumerated() {
            write(bits, at: Address.savegame &+ Savegame.enemies &+ 4 * UInt32(map))
        }
    }

    func enemies(count: Int) -> [UInt32] {
        (0..<count).map { word(Address.savegame &+ Savegame.enemies &+ 4 * UInt32($0)) }
    }

    func signedHalf(_ address: UInt32) -> Int { Int(Int16(bitPattern: half(address))) }

    /// A place of the original in metres on its own axes.
    func vector(at pointer: UInt32) -> SIMD3<Float> {
        SIMD3(
            Float(signedWord(pointer)), Float(signedWord(pointer &+ 4)), Float(signedWord(pointer &+ 8))) / 4096
    }

    /// Q12, with Z on the axis of the original.
    static func fixed(_ point: SIMD2<Float>) -> SIMD2<UInt32> {
        [fixed(point.x), fixed(-point.y)]
    }

    static func fixed(_ value: Float) -> UInt32 { UInt32(bitPattern: Int32((value * 4096).rounded())) }

    private mutating func write(_ items: [Int: Int]) {
        let slots = items.sorted { $0.key < $1.key }.prefix(Savegame.itemCount)
        for index in 0..<Savegame.itemCount {
            let slot = Address.savegame &+ Savegame.items &+ UInt32(index) * Savegame.itemSize
            let item = index < slots.count ? slots[index] : nil
            write(item.map { UInt8($0.key) } ?? Savegame.noItem, at: slot)
            write(item.map { UInt8(clamping: $0.value) } ?? 0, at: slot &+ 1)
        }
        write(UInt8(Savegame.itemCount), at: Address.savegame &+ Savegame.itemSlots)
    }

    private mutating func write(_ flags: Set<Int>) {
        var words = [UInt32](repeating: 0, count: Savegame.flagWords)
        for flag in flags where words.indices.contains(flag >> 5) { words[flag >> 5] |= 1 << UInt32(flag & 31) }
        for (index, word) in words.enumerated() {
            write(word, at: Address.savegame &+ Savegame.flags &+ 4 * UInt32(index))
        }
    }
}
