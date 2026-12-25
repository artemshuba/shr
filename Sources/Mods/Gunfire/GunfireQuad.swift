import AtomicBase
import SHCore
import simd

/// A rectangle of the mesh, in the renderer's space. ``GunfireShader`` explains its numbers.
struct GunfireQuad {
    typealias View = CameraView

    /// The middle of the picture that it shows.
    let middle: SIMD3<Float>
    /// Half of the sides, along `uv.x` and against `uv.y`.
    private let across, up: SIMD3<Float>
    private let strength, look: Float
    /// Of the corners at the top left, top right, bottom left and bottom right.
    private let colors: [SIMD3<Float>]

    /// A square that faces the viewer.
    init(
        facing view: View, at middle: SIMD3<Float>, radius: Float, color: SIMD3<Float>, strength: Float, look: Float
    ) {
        self.init(
            middle: middle, across: view.right * radius, up: view.up * radius,
            colors: Array(repeating: color, count: 4),
            strength: strength, look: look)
    }

    /// Smoke that faces the viewer.
    /// - Parameters:
    ///   - length: From the middle to the end of a puff that is longer than wide.
    ///   - light: Tells the light at each corner.
    init(
        facing view: View, at middle: SIMD3<Float>, radius: Float, length: SIMD3<Float>, opacity: Float, look: Float,
        light: (SIMD3<Float>) -> SIMD3<Float>
    ) {
        // Only what the viewer sees of the length counts. Along the line of sight a long puff looks round.
        let seen = SIMD2(simd_dot(length, view.right), simd_dot(length, view.up))
        let way = simd_length(seen) > 1e-6 ? simd_normalize(seen) : [1, 0]
        let across = (view.right * way.x + view.up * way.y) * max(radius, simd_length(seen))
        let up = (view.up * way.x - view.right * way.y) * radius
        let corners = [middle - across + up, middle + across + up, middle - across - up, middle + across - up]
        self.init(middle: middle, across: across, up: up, colors: corners.map(light), strength: opacity, look: look)
    }

    /// A strip that keeps its line in the world and turns its flat side to the viewer.
    init(
        from start: SIMD3<Float>, along way: SIMD3<Float>, halfWidth: Float, view: View, color: SIMD3<Float>,
        strength: Float, look: Float
    ) {
        let middle = start + way / 2, side = simd_cross(way, view.eye - middle)
        // Seen exactly from behind, the strip has no flat side, and the burst hides it anyway.
        let up = simd_length(side) > 1e-6 ? simd_normalize(side) * halfWidth : .zero
        self.init(
            middle: middle, across: way / 2, up: up, colors: Array(repeating: color, count: 4), strength: strength,
            look: look)
    }

    private init(
        middle: SIMD3<Float>, across: SIMD3<Float>, up: SIMD3<Float>, colors: [SIMD3<Float>], strength: Float,
        look: Float
    ) {
        self.middle = middle
        self.across = across
        self.up = up
        self.colors = colors
        self.strength = strength
        self.look = look
    }

    func append(to vertices: inout [Vertex]) {
        for corner in [0, 1, 2, 2, 1, 3] {
            let u = Float(corner & 1), v = Float(corner >> 1), color = colors[corner]
            let point = middle + across * (u * 2 - 1) + up * (1 - v * 2)
            vertices.append(
                Vertex(
                    position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
                    uv: Vector2(u, v), uv1: Vector2(strength, look)))
        }
    }
}
