import SH1Assets

/// The outline of the body that shoves Harry out of the way. Native X and Z in Q12.
///
/// Nine points go around the body. The boss is far too large for a cylinder, so the original keeps Harry out of this
/// shape itself: first where it was, then where it is now.
struct SplitHeadHull: Sendable {
    typealias Point = SIMD2<Int>

    /// What the outline does to Harry on one update.
    struct Shove: Equatable, Sendable {
        /// How far he has to go.
        var offset = Point.zero
        /// How far the last move of the body went into him. It is what hurts.
        var force = Point.zero
    }

    /// An edge that touches Harry, and what the search has made of it.
    private struct Contact {
        var edge: SplitHeadEdge
        let index: Int
        /// The way and the distance that take Harry out of the edge.
        var heading = 0, depth = 0

        /// Back through the edge that Harry is behind.
        mutating func leave(_ harry: Point) {
            heading = SplitHeadHull.heading(from: harry, to: edge.contact)
            depth = SplitHeadHull.harryRadius + edge.distance
        }
    }

    /// What the last search has found for one edge.
    private struct Memory {
        var part = SplitHeadEdge.Part.start
        var isOutside = false
    }

    private static let count = 9
    /// The outer radius of Harry's cylinder.
    static let harryRadius = 1228
    /// The keys of the bite where its mouth shoves without a hurt, ANIM_TIME_RANGE_CHECK.
    private static let snapping = 14...33

    private(set) var points = Array(repeating: Point.zero, count: count)
    /// sharedData_800D5AAE. The two points between the jaws only count while the head is open.
    private var first = 0
    private var memory = Array(repeating: Memory(), count: count)

    /// sharedFunc_800D3B30, before it looks for Harry.
    mutating func fit(_ pose: EnemyPose, spots: [SIMD3<Int>], isOpen: Bool) {
        func point(_ joint: Int, _ spot: Int, mirrored: Bool = false) -> SIMD3<Int> {
            let v = spots[spot]
            return pose.joint(joint, point: mirrored ? [-v.x, v.y, v.z] : v)
        }
        func middle(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> SIMD3<Int> { (a &+ b) &>> 1 }

        let right = point(19, 2), left = point(23, 2, mirrored: true)
        let outline = [
            middle(point(17, 0), point(21, 0, mirrored: true)),
            right, point(19, 3), point(2, 1, mirrored: true), point(3, 4),
            point(7, 4, mirrored: true), point(2, 1), point(23, 3, mirrored: true),
            isOpen ? left : middle(left, right),
        ]
        points = outline.map { [$0.x, $0.z] }
        first = isOpen ? 0 : 2
    }

    /// sharedFunc_800D3388, how far Harry has to go so that the outline lets go of him.
    ///
    /// - Parameter key: The key of the body, for the mouth of the bite.
    /// - Returns: The offset, and whether the snapping mouth is what touches him.
    mutating func push(_ harry: Point, key: Int) -> (offset: Point, isMouth: Bool) {
        let previous = memory
        var contacts = touch(harry)
        separate(&contacts, from: harry, previous: previous)

        var offset = Point.zero, isMouth = false
        for contact in contacts {
            offset &+= GroanerMovement.offset(contact.depth, along: contact.heading)
            if Self.snapping.contains(key) && (contact.index < 2 || contact.index > 6) { isMouth = true }
        }
        return (offset, isMouth)
    }

    /// The edges within Harry's radius, in their order around the body.
    private mutating func touch(_ harry: Point) -> [Contact] {
        var contacts = [Contact]()
        for index in 0..<first { memory[index] = Memory() }
        for index in first..<Self.count {
            let edge = SplitHeadEdge(harry, from: points[index], to: points[after(index)])
            memory[index] = Memory(part: edge.part, isOutside: edge.isOutside)
            if edge.distance <= Self.harryRadius { contacts.append(Contact(edge: edge, index: index)) }
        }
        return contacts
    }

    private func after(_ index: Int) -> Int { index == Self.count - 1 ? first : index + 1 }
    private func before(_ index: Int) -> Int { index == first ? Self.count - 1 : index - 1 }

    /// Tries five rules in their order. The first one that fits any edge decides, and drops the other edges.
    private mutating func separate(_ contacts: inout [Contact], from harry: Point, previous: [Memory]) {
        guard !contacts.isEmpty else { return }

        // He is outside: at an edge, at a corner between two edges, or beside anything that faces him.
        if keepOut(&contacts, of: harry, where: { list, i in list[i].edge.isOutside && list[i].edge.part == .middle })
            || keepOut(
                &contacts, of: harry, skipping: true, where: { list, i in isCorner(list, i) })
            || keepOut(&contacts, of: harry, where: { list, i in list[i].edge.isOutside })
        {
            return
        }

        // He has passed an edge since the last search, so he goes back through it.
        let outline = self
        if pullOut(&contacts, of: harry, previous: previous, where: { outline.crossed($0, previous) })
            || pullOut(&contacts, of: harry, previous: previous, where: { outline.turnedCorner($0, previous) })
        {
            return
        }

        for i in contacts.indices { contacts[i].leave(harry) }
    }

    private func isCorner(_ contacts: [Contact], _ i: Int) -> Bool {
        let next = contacts[(i + 1) % contacts.count]
        return contacts[i].edge.part == .end && next.edge.part == .start && after(contacts[i].index) == next.index
    }

    private func crossed(_ index: Int, _ previous: [Memory]) -> Bool {
        let old = previous[index], back = previous[before(index)], next = previous[after(index)]
        guard old.part == .middle else { return false }

        return old.isOutside || back.part == .end && back.isOutside || next.part == .start && next.isOutside
    }

    private func turnedCorner(_ index: Int, _ previous: [Memory]) -> Bool {
        let old = previous[index]
        guard old.part != .middle else { return false }

        return old.isOutside || previous[old.part == .start ? before(index) : after(index)].isOutside
    }

    /// The original writes the edges that fit over the head of the list that it still reads. A later test of a
    /// corner can see one of them.
    private func keepOut(
        _ contacts: inout [Contact], of harry: Point, skipping: Bool = false, where fits: ([Contact], Int) -> Bool
    ) -> Bool {
        var kept = 0, i = 0
        while i < contacts.count {
            defer { i += 1 }
            guard fits(contacts, i) else { continue }

            contacts[kept] = contacts[i]
            contacts[kept].heading = Self.heading(from: contacts[kept].edge.contact, to: harry)
            contacts[kept].depth = Self.harryRadius - contacts[kept].edge.distance
            kept += 1
            if skipping { i += 1 }
        }
        if kept > 0 { contacts.removeSubrange(kept...) }
        return kept > 0
    }

    private mutating func pullOut(
        _ contacts: inout [Contact], of harry: Point, previous: [Memory], where fits: (Int) -> Bool
    ) -> Bool {
        let kept = contacts.filter { fits($0.index) }
        guard !kept.isEmpty else { return false }

        contacts = kept
        for i in contacts.indices {
            contacts[i].leave(harry)
            memory[contacts[i].index] = previous[contacts[i].index]
        }
        return true
    }

    private static func heading(from a: Point, to b: Point) -> Int { CombatAngles.angle(b.x - a.x, b.y - a.y) }
}
