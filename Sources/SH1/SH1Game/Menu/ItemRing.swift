/// The things that turn in the middle of the inventory: the part of Inventory_PlayerItemScroll that moves them.
package struct ItemRing: Sendable {
    package struct Place: Sendable, Equatable {
        /// The slot of the inventory. Nil for none.
        package fileprivate(set) var slot: Int?
        /// Q8, on the axes of the disc.
        package fileprivate(set) var position = SIMD3<Int>.zero
        /// Around the upright axis, 4096 for a whole turn.
        package fileprivate(set) var turn = 0
        /// Q12.
        package fileprivate(set) var scale = 4096
    }

    enum Way: Sendable { case left, right }

    /// Pictures from one thing to the next.
    private static let scrollLength = 8
    /// Pictures that a thing takes to come or go, and how much it grows with each.
    static let growthLength = 9
    private static let growth = 512
    private static let visibleCount = 7, reach = 3
    private static let full = 4096
    private static let height = 64, depth = -1024
    /// Out of sight.
    private static let farAway = 40 * 256
    /// The one in Harry's hands is above the others.
    private static let handPosition = SIMD3(0, -640, 0)
    private static let spin = -16, handSpin = 32

    package private(set) var places: [Place]
    package private(set) var hand = Place()
    /// The slot in the middle, which follows the selection.
    private(set) var center: Int
    private var timer = 0
    private let slotCount: Int

    /// Gfx_Items_Draw
    init(selection: Int, equipped: Int?, slotCount: Int) {
        self.slotCount = slotCount
        center = selection
        places = (0..<Self.visibleCount).map { index in
            var place = Place()
            place.slot = (selection - Self.reach + slotCount + index) % slotCount
            return place
        }
        hand.position = Self.handPosition
        hand.slot = equipped
    }

    /// func_800539A4: the thing that leaves on one side makes room for the next one on the other.
    mutating func turn(_ way: Way, to selection: Int) {
        let next = (selection + (way == .left ? slotCount - Self.reach : Self.reach)) % slotCount
        let old = (next + (way == .left ? Self.visibleCount : slotCount - Self.visibleCount)) % slotCount
        places[places.firstIndex { $0.slot == old } ?? 0].slot = next
    }

    /// One picture in which nothing else happens.
    mutating func roll(to selection: Int) {
        for index in places.indices { places[index].scale = Self.full }
        guard selection != center else {
            for index in places.indices { rest(index) }
            return
        }

        timer += 1
        let goesRight = selection == center + 1 || center - selection == slotCount - 1
        var shift = goesRight ? -timer : timer
        if timer == Self.scrollLength {
            timer = 0
            shift = 0
            center = selection
        }
        for index in places.indices {
            guard let distance = distance(of: index) else { continue }

            if shift == 0 { rest(index) } else { place(index, at: distance, shift: shift) }
            if abs(distance) > Self.reach { places[index].position.x = Self.farAway }
        }
    }

    private mutating func rest(_ index: Int) {
        guard let distance = distance(of: index) else { return }

        if distance == 0 {
            places[index].position = [0, Self.height, Self.depth]
        } else {
            place(index, at: distance, shift: 0)
        }
    }

    private mutating func place(_ index: Int, at distance: Int, shift: Int) {
        let angle = distance << 10 + shift << 7
        places[index].position = [
            CombatAngles.sine(angle / 3) / 3, Self.height, abs(CombatAngles.sine(angle >> 2)) + Self.depth,
        ]
        places[index].turn = -((distance << 10) / 3 + (shift << 7) / 3)
    }

    /// How many places a thing is from the middle, on the shorter way around.
    private func distance(of index: Int) -> Int? {
        guard let slot = places[index].slot else { return nil }

        let distance = slot - center
        guard abs(distance) >= slotCount / 2 else { return distance }

        return distance > 0 ? distance - slotCount : distance + slotCount
    }

    /// The thing of a slot gets smaller.
    mutating func shrink(_ slot: Int, time: Int) {
        for index in places.indices where places[index].slot == slot {
            places[index].scale = Self.full - time * Self.growth
        }
    }

    mutating func hold(_ slot: Int) { hand.slot = slot }

    /// The thing in Harry's hands gets larger or smaller.
    mutating func growHand(time: Int) { hand.scale = time * Self.growth }

    mutating func shrinkHand(time: Int) { hand.scale = Self.full - time * Self.growth }

    mutating func spin(_ selection: Int) {
        for index in places.indices where places[index].slot == selection { places[index].turn += Self.spin }
        hand.turn += Self.handSpin
    }
}
