import simd

/// Finds the pieces of litter near a place without looking at all of them.
struct LitterGrid {
    /// Metres along each side of a cell.
    private static let cell: Float = 1

    private var cells = [SIMD2<Int32>: [Int]]()
    /// The cell of each piece.
    private var keys = [SIMD2<Int32>]()

    /// Adds the next piece.
    mutating func add(at place: SIMD3<Float>) {
        let key = Self.key([place.x, place.z])
        cells[key, default: []].append(keys.count)
        keys.append(key)
    }

    mutating func move(_ index: Int, to place: SIMD3<Float>) {
        let key = Self.key([place.x, place.z]), old = keys[index]
        guard key != old else { return }

        cells[old]?.removeAll { $0 == index }
        cells[key, default: []].append(index)
        keys[index] = key
    }

    /// The pieces in the cell of a place and in the eight around it.
    func pieces(around place: SIMD2<Float>) -> [Int] {
        let center = Self.key(place)
        return (-1...1).flatMap { x in (-1...1).flatMap { z in cells[center &+ SIMD2(x, z)] ?? [] } }
    }

    private static func key(_ place: SIMD2<Float>) -> SIMD2<Int32> {
        let cell = (place / Self.cell).rounded(.down)
        return SIMD2(Int32(cell.x), Int32(cell.y))
    }
}
