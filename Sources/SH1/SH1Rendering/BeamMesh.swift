import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SHCore
import simd

/// Particle_HyperBlasterBeamDraw and Particle_BeamDraw both use
/// one-pixel diagonal strips from the same page. Only the laser adds
/// the background colour and a textured four-pixel endpoint.
@MainActor
final class BeamMesh {
    typealias V = SIMD3<Float>
    /// The color of the cord, and the one in the dark. Particle_BeamDraw, header byte 0x1a of the overlay: 1 on the
    /// opening street, which has only the first, and 2 on the dark maps.
    static let cordColor = 255, darkCordColor = 48

    private let sight = MeshComponent(mesh: Mesh(vertices: []))
    private let starter = MeshComponent(mesh: Mesh(vertices: []))
    private let atlas: BeamAtlas
    private var activeSight = false
    private var activeCord = false
    /// Whether the flashlight of a dark map is off. The cord follows the switch, without the fade.
    var isDark = false
    /// What the brightness screen adds to the opaque cord.
    var brightness: Float = 0 {
        didSet { (starter.material as? ShaderMaterial)?.parameters.vector0.x = max(0, brightness - 4) / 248 }
    }

    init(parent: Node, atlas: BeamAtlas, programmable: Bool) {
        self.atlas = atlas
        let tex = TextureAsset(width: 16, height: 8, bytes: atlas.rgba)
        func install(_ part: MeshComponent, name: String, shader: String, additive: Bool) {
            if programmable {
                part.material = ShaderMaterial(
                    shaderID: shader, textures: [.generated(tex, colorEncoding: .linear)],
                    fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
            } else {
                let material = TextureMaterial(
                    diffuse: .generated(tex), lightingEnabled: false,
                    blendMode: additive ? .additive : .alphaBlend, cullMode: .none)
                material.usesVertexColor = true
                part.material = material
            }
            part.castsShadows = false
            let node = Node(name: name)
            node.addComponent(part)
            parent.addChild(node)
        }
        install(sight, name: "Hyper Blaster sight", shader: CombatPalette.beamID, additive: true)
        install(starter, name: "Starter cord", shader: CombatPalette.cordID, additive: false)
        if programmable { ShaderWarmup.add([CombatPalette.beamID, CombatPalette.cordID], to: parent) }
    }

    func update(_ beam: BlasterBeam?, cord: StarterCord?, view: CameraView, origin: V, fov: Float) {
        if activeSight || beam != nil {
            activeSight = beam != nil
            let vertices = beam.map { Self.vertices($0, view: view, origin: origin, fov: fov) } ?? []
            sight.mesh.mutateVertices { $0 = vertices }
        }
        if activeCord || cord != nil {
            activeCord = cord != nil
            let vertices =
                cord.map {
                    Self.vertices(
                        $0, view: view, origin: origin, fov: fov, color: isDark ? Self.darkCordColor : Self.cordColor)
                } ?? []
            starter.mesh.mutateVertices { $0 = vertices }
        }
    }

    /// What the last update draws on a ray. The cord and the end of the sight cover the picture, the beam adds to it.
    func layers(on ray: LampOcclusion.Ray) -> [WhitePixel.Layer] {
        layers(of: sight, on: ray) { $0.x >= 8 } + layers(of: starter, on: ray) { _ in false }
    }

    private func layers(
        of part: MeshComponent, on ray: LampOcclusion.Ray, adds: (SIMD2<Int>) -> Bool
    ) -> [WhitePixel.Layer] {
        let vertices = part.mesh.vertices
        return stride(from: 0, to: vertices.count, by: 3).compactMap { first in
            let corners = vertices[first..<(first + 3)]
            let points = corners.map { V($0.position.x, $0.position.y, $0.position.z) }
            guard let crossing = RayCrossing(points[...], from: ray.eye, along: ray.way) else { return nil }

            let uv = crossing.blend(corners.map { SIMD2<Float>($0.uv.x * 16, $0.uv.y * 8) })
            let place = SIMD2<Int>(simd_clamp(uv, .zero, [15, 7]), rounding: .down)
            guard let texel = WhitePixel.texel(atlas.rgba, width: 16, at: place) else { return nil }

            let tint = crossing.blend(corners.map { V($0.color.x, $0.color.y, $0.color.z) }) * 255
            let color = WhitePixel.modulated(texel, by: SIMD3<Int>(tint, rounding: .toNearestOrAwayFromZero))
            return WhitePixel.Layer(
                depth: crossing.distance * ray.depth, paint: adds(place) ? .adds(color) : .replaces(color))
        }
    }

    private struct Projection {
        let view: CameraView
        let rgb: V
        let pixel: Float

        init(_ view: CameraView, fov: Float, rgb: V) {
            self.view = view
            self.rgb = rgb
            pixel = PALCamera.pixel(fov: fov)
        }

        func depth(_ point: V) -> Float { view.depth(of: point) }

        func vertex(_ point: V, _ u: Int, _ v: Int, _ intensity: Int) -> Vertex {
            let tint = rgb * (Float(intensity & 255) / 255)
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(tint.x, tint.y, tint.z),
                uv: Vector2((Float(u) + 0.5) / 16, (Float(v) + 0.5) / 8))
        }

        func strip(_ a: V, _ b: V, z0: Float, z1: Float, bucket: Int, from: Int, to: Int) -> [Vertex] {
            let delta = view.place(of: b) / z1 - view.place(of: a) / z0
            let side: Float = delta.x * delta.y < 0 ? -1 : 1
            let step = (view.pictureRight * side - view.pictureUp) * pixel
            let row = bucket >> 5
            let p = vertex(a, 10, row, from)
            let q = vertex(b, 10, row, to)
            let r = vertex(a + step * z0, 13, row, from)
            let s = vertex(b + step * z1, 13, row, to)
            return [p, q, r, r, q, s]
        }
    }

    static func vertices(_ cord: StarterCord, view: CameraView, origin: V, fov: Float, color: Int = cordColor)
        -> [Vertex]
    {
        let picture = Projection(view, fov: fov, rgb: [1, 1, 1])
        let a = cord.right - origin, b = cord.left - origin
        let z0 = picture.depth(a), z1 = picture.depth(b)
        let bucket = Int(z0 * 32)
        // The regular daylight callback tests only the right-hand bucket.
        guard (1...158).contains(bucket), z1 > 0 else { return [] }
        return picture.strip(a, b, z0: z0, z1: z1, bucket: bucket, from: color, to: color)
    }

    static func vertices(_ beam: BlasterBeam, view: CameraView, origin: V, fov: Float) -> [Vertex] {
        let rgb: V =
            switch beam.color {
            case .red: [1, 0, 0]
            case .yellow: [1, 1, 0]
            case .green: [0, 1, 0]
            }
        let picture = Projection(view, fov: fov, rgb: rgb)
        // gte_stszotz reads SZ >> 2. One further shift gives 32
        // buckets per metre. Equal buckets are drawn in reverse order.
        var packets: [(depth: Int, vertices: [Vertex])] = []
        var a = beam.point(0) - origin
        for i in 0..<beam.count {
            let b = beam.point(i + 1) - origin
            defer { a = b }
            let z0 = picture.depth(a), z1 = picture.depth(b)
            let bucket = Int(z0 * 32)
            guard (1...254).contains(bucket), z1 > 0 else { continue }
            if (1...254).contains(Int(z1 * 32)) {
                let level = 255 - 17 * i
                let strip = picture.strip(a, b, z0: z0, z1: z1, bucket: bucket, from: level, to: level - 17)
                packets.append((bucket, strip))
            }
            if i + 1 == beam.count {
                // Bias the end cap towards the eye to keep it on the wall.
                let cap = b - view.pictureForward / 256
                let size = 4 * picture.pixel * z1
                packets.append(
                    (
                        bucket,
                        [
                            picture.vertex(cap, 3, 0, 192),
                            picture.vertex(cap - view.pictureUp * size, 3, 4, 192),
                            picture.vertex(cap + view.pictureRight * size, 7, 0, 192),
                        ]
                    ))
            }
        }
        return packets.reversed().sorted { $0.depth > $1.depth }.flatMap(\.vertices)
    }
}
