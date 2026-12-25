import AtomicBase
import Foundation
import SH1Assets
import simd

/// How much light of the windows arrives everywhere in a room, straight and by way of its walls, floor and furniture.
///
/// A grid of points keeps for each the mean light from all sides and the direction it comes from. ``LitRoom`` reads
/// both from two textures. The room does not change, so this is measured once.
struct RoomProbes: Sendable {
    /// Metres between two points.
    static let spacing: Float = 0.25
    /// Metres between two samples on a window.
    private static let sample: Float = 0.25
    /// Rays from each point that look for lit surfaces.
    private static let rays = 96
    /// How often the light is thrown back.
    private static let bounces = 3
    /// Metres. Longer than any room.
    private static let reach: Float = 40
    /// A point that sees more than this share of undrawn sides is in a wall or in the furniture.
    private static let hidden: Float = 0.15

    private struct Point {
        /// The mean of the light from all sides, as a white wall would return it.
        var color = SIMD3<Float>.zero
        /// Where it comes from. The length is 1 for a single direction and 0 for light from everywhere.
        var direction = SIMD3<Float>.zero
    }

    /// Light on its way to one point.
    private struct Sum {
        var color = SIMD3<Float>.zero, direction = SIMD3<Float>.zero

        /// - Parameter light: What a white wall that faces the source would return.
        mutating func add(_ light: SIMD3<Float>, from way: SIMD3<Float>) {
            color += light / 4
            direction += way * light.y / 4
        }

        var point: Point { Point(color: color, direction: color.y > 0 ? direction / color.y : .zero) }
    }

    let low: SIMD3<Float>
    let counts: SIMD3<Int>
    private var points: [Point]

    /// - Parameter batches: What stands in the room and around it.
    init(_ lighting: RoomLighting, batches: [MapScene.Batch]) {
        let volume = lighting.volume, size = (volume.high - volume.low) / Self.spacing
        low = volume.low
        counts = SIMD3(Int(size.x.rounded(.up)), Int(size.y.rounded(.up)), Int(size.z.rounded(.up))) &+ 1
        points = []

        let tracer = RoomTracer(
            batches.filter { !lighting.outside.contains($0.texture) }.flatMap {
                ($0.corners + $0.overlays).map(\.position)
            })
        let ways = Self.ways
        let sights = map { place in ways.map { tracer.first(from: place, along: $0 * Self.reach) } }
        let isHidden = sights.map { hits in
            Float(hits.count { $0?.isFront == false }) > Self.hidden * Float(ways.count)
        }
        let straight = map { place in Self.daylight(at: place, lighting.panels, tracer) }
        points = straight.map(\.point)
        fill(isHidden)
        for _ in 0..<Self.bounces {
            let last = self
            let sums = map { place, index in
                var sum = Sum()
                for (way, hit) in zip(ways, sights[index]) {
                    guard let hit, hit.isFront else { continue }

                    let light = last.light(at: place + way * Self.reach * hit.distance, facing: hit.normal)
                    sum.add(light * lighting.bounce * 4 / Float(ways.count), from: way)
                }
                return sum
            }
            points = zip(straight, sums).map {
                Sum(color: $0.color + $1.color, direction: $0.direction + $1.direction).point
            }
            fill(isHidden)
        }
        for index in points.indices {
            let color = points[index].color + lighting.rest
            points[index].direction *= points[index].color.y / color.y
            points[index].color = color
        }
    }

    /// What a white wall at a place returns.
    func light(at place: SIMD3<Float>, facing normal: SIMD3<Float>) -> SIMD3<Float> {
        // One step off the wall, all points around are in front of it.
        let point = self.point(at: (place - low) / Self.spacing + normal)
        return point.color * Self.share(point.direction, facing: normal)
    }

    /// The mean of the light from all sides at a place in the air.
    func mean(at place: SIMD3<Float>) -> SIMD3<Float> { point(at: (place - low) / Self.spacing).color }

    /// Blends the points around a place on the grid.
    private func point(at place: SIMD3<Float>) -> Point {
        let last = SIMD3<Float>(Float(counts.x), Float(counts.y), Float(counts.z)) - 1.001
        let cell = simd_clamp(place, .zero, last)
        let corner = SIMD3(Int(cell.x), Int(cell.y), Int(cell.z)), share = cell - floor(cell)
        var color = SIMD3<Float>.zero, direction = SIMD3<Float>.zero
        for index in 0..<8 {
            let step = SIMD3(index & 1, index >> 1 & 1, index >> 2)
            let weights = SIMD3<Float>(
                step.x == 1 ? share.x : 1 - share.x, step.y == 1 ? share.y : 1 - share.y,
                step.z == 1 ? share.z : 1 - share.z)
            let point = points[self.index(corner &+ step)], weight = weights.x * weights.y * weights.z
            color += point.color * weight
            direction += point.direction * weight
        }
        return Point(color: color, direction: direction)
    }

    /// The mean light and the direction, level by level from left to right.
    func textures() -> [TextureAsset] {
        let width = counts.x * counts.y
        func texture(_ value: (Point) -> SIMD3<Float>) -> TextureAsset {
            var halves = [Float16](repeating: 1, count: width * counts.z * 4)
            for z in 0..<counts.z {
                for y in 0..<counts.y {
                    for x in 0..<counts.x {
                        let texel = (z * width + y * counts.x + x) * 4, value = value(points[index([x, y, z])])
                        for channel in 0..<3 { halves[texel + channel] = Float16(value[channel]) }
                    }
                }
            }
            return TextureAsset(
                width: width, height: counts.z, pixelFormat: .rgba16Float, bytes: halves.withUnsafeBytes(Array.init))
        }
        return [texture(\.color), texture(\.direction)]
    }

    /// How much more or less than the mean a wall receives. Hazel's fit for light with one main direction, which
    /// LitRoom.metal repeats.
    private static func share(_ direction: SIMD3<Float>, facing normal: SIMD3<Float>) -> Float {
        let length = min(simd_length(direction), 1)
        guard length > 0.001 else { return 1 }

        let facing = 0.5 + 0.5 * simd_dot(direction, normal) / length
        let power = 1 + 2 * length, even = (1 - length) / (1 + length)
        return even + (1 - even) * (power + 1) * pow(max(facing, 0), power)
    }

    /// Directions spread evenly over a sphere, as on a sunflower.
    private static let ways: [SIMD3<Float>] = (0..<rays).map { index in
        let golden = Float.pi * (3 - Float(5).squareRoot()), angle = Float(index) * golden
        let y: Float = 1 - 2 * (Float(index) + 0.5) / Float(rays)
        let radius: Float = (1 - y * y).squareRoot()
        return [radius * cos(angle), y, radius * sin(angle)]
    }

    private static func daylight(
        at place: SIMD3<Float>, _ panels: [RoomLighting.Panel], _ tracer: RoomTracer
    ) -> Sum {
        var sum = Sum()
        for panel in panels {
            let columns = max(1, Int((panel.size.x / sample).rounded(.up)))
            let rows = max(1, Int((panel.size.y / sample).rounded(.up)))
            let area = panel.size.x * panel.size.y / Float(columns * rows)
            let across = simd_normalize(simd_cross([0, 1, 0], panel.direction))
            let up = simd_cross(panel.direction, across)
            for index in 0..<columns * rows {
                let u = (Float(index % columns) + 0.5) / Float(columns) - 0.5
                let v = (Float(index / columns) + 0.5) / Float(rows) - 0.5
                let ray = panel.middle + across * u * panel.size.x + up * v * panel.size.y - place
                // The window is not a point, so its light does not grow without limit close to it.
                let square = max(simd_length_squared(ray), area), way = ray / square.squareRoot()
                let facing = -simd_dot(way, panel.direction)
                guard facing > 0, !tracer.isBlocked(from: place, along: ray) else { continue }

                sum.add(panel.color * area * facing / (square * .pi), from: way)
            }
        }
        return sum
    }

    private func index(_ cell: SIMD3<Int>) -> Int { (cell.z * counts.y + cell.y) * counts.x + cell.x }

    /// Asks for a value at every point, on all processors.
    private func map<Value: Sendable>(_ value: @Sendable (SIMD3<Float>) -> Value) -> [Value] {
        map { place, _ in value(place) }
    }

    private func map<Value: Sendable>(_ value: @Sendable (SIMD3<Float>, Int) -> Value) -> [Value] {
        let low = low, counts = counts, count = counts.x * counts.y * counts.z, row = counts.x
        return [Value](unsafeUninitializedCapacity: count) { buffer, initialized in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.concurrentPerform(iterations: count / row) { line in
                for x in 0..<row {
                    let cell = SIMD3<Float>(Float(x), Float(line % counts.y), Float(line / counts.y))
                    let index = line * row + x
                    buffer.initializeElement(at: index, to: value(low + cell * Self.spacing, index))
                }
            }
            initialized = count
        }
    }

    /// Gives the points in walls and furniture the light around them, because the surfaces read some of them.
    private mutating func fill(_ isHidden: [Bool]) {
        var isEmpty = isHidden
        for index in points.indices where isEmpty[index] { points[index] = Point() }
        while isEmpty.contains(true) {
            var next = isEmpty
            for z in 0..<counts.z {
                for y in 0..<counts.y {
                    for x in 0..<counts.x where isEmpty[index([x, y, z])] {
                        let around = neighbours(of: [x, y, z]).filter { !isEmpty[$0] }.map { points[$0] }
                        guard !around.isEmpty else { continue }

                        let share = 1 / Float(around.count)
                        points[index([x, y, z])] = Point(
                            color: around.reduce(.zero) { $0 + $1.color } * share,
                            direction: around.reduce(.zero) { $0 + $1.direction } * share)
                        next[index([x, y, z])] = false
                    }
                }
            }
            guard next != isEmpty else { return }
            isEmpty = next
        }
    }

    private func neighbours(of cell: SIMD3<Int>) -> [Int] {
        let steps: [SIMD3<Int>] = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]
        return steps.map { cell &+ $0 }.filter { all($0 .>= SIMD3.zero) && all($0 .< counts) }.map(index)
    }
}
