import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SHCore
import simd

/// BLD.TIM, PAL texture page 11. A single destination-aware mesh on
/// Apple GPUs. The fallback separates additive and alpha materials.
@MainActor
final class CombatParticles {
    /// The color of the muzzle flash in a dark map, in 1/128 of its texture. ``CombatPalette/kernel`` has the same.
    private static let nightFlash = SIMD3(96, 96, 64)
    /// How far before the middle of a body that covers nothing the engine sorts what is in front of it, in metres.
    private static let lead: Float = 0.5

    private let light = MeshComponent(mesh: Mesh(vertices: []))
    private let blood = MeshComponent(mesh: Mesh(vertices: []))
    /// What is nearer than a body that covers nothing. The engine draws such meshes one after another, by their
    /// middles, and the original every packet by itself. Drawn before the body, blood would only darken the dark room
    /// behind it.
    private let front = MeshComponent(mesh: Mesh(vertices: []))
    private var active = false

    private let programmable: Bool
    private let atlas: Atlas
    /// Of the last ``update(_:view:origin:fog:)``, from the back to the front.
    private var packets = [Quad]()
    /// The color of smoke in a dark map, in 1/128 of its texture.
    private var smokeTint = SIMD3<Int>.zero

    /// Lets the spray of a hit fade out instead of leaving squares of fog, unlike the original.
    var fadesSmoothly = false {
        didSet { (light.material as? ShaderMaterial)?.parameters.vector0.x = fadesSmoothly ? 1 : 0 }
    }

    /// Leaves out the flash and the smoke of the weapons, because a mod draws its own.
    var hidesGunfire = false
    /// Leaves out the spray of a hit, because a mod draws its own. The stains and pools stay.
    var hidesSpray = false

    /// Draws the effects as in a dark map, without fog. `nil` for the day.
    /// - Parameter brightness: What the brightness screen adds to the picture. Blood does not go below it.
    func setNight(_ environment: LightEnvironment?, brightness: Float = 0) {
        smokeTint = environment.map { $0.tint &>> 5 } ?? .zero
        setDark(tint: environment.map { SIMD3<Float>($0.tint &>> 5) }, lift: max(0, brightness - 4))
    }

    /// - Parameters:
    ///   - tint: The 8-bit color of the light where the dark has no fog, or `nil` by day.
    ///   - lift: What the brightness setting adds to every pixel, in 8-bit levels.
    func setDark(tint: SIMD3<Float>?, lift: Float) {
        guard let material = light.material as? ShaderMaterial else { return }

        // Zero is the day, so the level of the brightness screen counts from one.
        material.parameters.vector0.y = tint == nil ? 0 : (lift / 8).rounded(.down) + 1
        material.parameters.vector1 = tint.map { SIMD4($0, 0) } ?? .zero
    }

    init(parent: Node, atlas: Atlas, programmable: Bool) {
        self.programmable = programmable
        self.atlas = atlas
        light.castsShadows = false
        blood.castsShadows = false
        if programmable {
            let raw = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
            light.material = ShaderMaterial(
                shaderID: CombatPalette.id,
                textures: [.generated(raw, colorEncoding: .linear)],
                fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
            front.castsShadows = false
            front.material = light.material
            for (mesh, name) in [(light, "Weapon and contact particles"), (front, "Particles before a body")] {
                let node = Node(name: name)
                node.addComponent(mesh)
                parent.addChild(node)
            }
            ShaderWarmup.add([CombatPalette.id], to: parent)
            return
        }
        // The fixed blend fallback approximates subtractive blood with
        // a tinted alpha mask. Keep the flash, smoke and fog pages intact.
        var pixels = atlas.rgba
        for page in [0, 6] {
            for y in 0..<256 {
                for x in 0..<256 {
                    let i = ((y + (page >> 2) * 256) * atlas.atlasWidth + (page & 3) * 256 + x) * 4
                    guard pixels[i + 3] != 0 else { continue }
                    pixels[i + 3] = UInt8(min(255, Int(pixels[i + 2]) * 2))
                    pixels[i] = pixels[i + 2] / 2
                    pixels[i + 1] = page == 6 ? pixels[i] : 4
                    pixels[i + 2] = 6
                }
            }
        }
        let tex = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: pixels)
        for (mesh, additive) in [(light, true), (blood, false)] {
            let material = TextureMaterial(
                diffuse: .generated(tex), lightingEnabled: false,
                blendMode: additive ? .additive : .alphaBlend, cullMode: .none)
            material.usesVertexColor = true
            mesh.material = material
            let node = Node(name: additive ? "Muzzle flash and smoke" : "Impacts")
            node.addComponent(mesh)
            parent.addChild(node)
        }
    }

    typealias V = SIMD3<Float>

    private struct Quad {
        private static let triangles = [[0, 1, 2], [2, 1, 3]]

        let corners: [V]
        let tile: CombatTile
        let distance: Float

        /// The texel of the atlas that a ray meets.
        func texel(on ray: LampOcclusion.Ray) -> SIMD2<Int>? {
            for triangle in Self.triangles {
                let points = triangle.map { corners[$0] }
                guard let crossing = RayCrossing(points[...], from: ray.eye, along: ray.way) else { continue }

                let place = crossing.blend(triangle.map { SIMD2<Float>(tile.texel($0) &+ tile.pageOrigin) })
                return SIMD2<Int>(place, rounding: .toNearestOrAwayFromZero)
            }
            return nil
        }

        func append(to vertices: inout [Vertex], fog: Bool, programmable: Bool) {
            let tint: V
            let tileIntensity = Float(tile.intensity)
            if programmable {
                tint = [Float(tile.kind.rawValue) / 3, tileIntensity / 255, fog ? 1 : 0]
            } else {
                let fade = fog ? max(0, min(1, (12 - distance) / 9)) : 1
                switch tile.kind {
                case .flash:
                    tint = [0.375, 0.375, 0.125]
                case .smoke:
                    tint = V(repeating: tileIntensity / 128 * fade)
                case .blood, .stain: tint = V(repeating: 1)
                }
            }
            for index in Self.triangles.joined() {
                let pos = corners[index]
                let texel = tile.texel(index) &+ tile.pageOrigin
                let uv = (SIMD2<Float>(Float(texel.x), Float(texel.y)) + 0.5) / 1024
                vertices.append(
                    Vertex(
                        position: Vector3(pos.x, pos.y, pos.z), color: Vector3(tint.x, tint.y, tint.z),
                        uv: Vector2(uv.x, uv.y)))
            }
        }
    }

    /// - Parameter bodies: The middles of those that cover nothing, in the renderer's space.
    func update(_ effects: CombatEffects, view: CameraView, origin: V, fog: Bool, bodies: [V] = []) {
        let flashes = hidesGunfire ? [] : effects.flashes
        let sprites = effects.sprites.filter { !($0.smoke ? hidesGunfire : hidesSpray) }
        let visible =
            !flashes.isEmpty || !sprites.isEmpty || !effects.stains.isEmpty || !effects.pools.isEmpty
            || !effects.fumes.isEmpty
        guard visible || active else { return }

        active = visible
        let eye = view.eye, right = view.pictureRight, up = view.pictureUp
        var packets = [Quad]()
        func add(_ tile: CombatTile, _ corners: [V], bias: Float = 0) {
            let distance = view.depth(of: corners.reduce(.zero, +) * 0.25) + bias
            packets.append(Quad(corners: corners, tile: tile, distance: distance))
        }
        func add(_ tile: CombatTile, top: V, bottom: V, across: V) {
            add(tile, [top - across, top + across, bottom - across, bottom + across])
        }
        for flash in flashes {
            for i in 0..<6 { add(flash.tile, flash.strip(i).map { $0 - origin }) }
        }

        // The PS1 packet carries a depth bias of 12, or 256 for a pool of the map. Keep the floor
        // geometry above coplanar pavement and bias its ordering bucket.
        let lift = V(0, 0.003, 0)
        for pool in effects.pools {
            let bias: Float = pool.isOfMap ? 1 : 12.0 / 256
            for z in 0..<4 {
                for x in 0..<4 {
                    let corners = [
                        pool.vertex(x, z), pool.vertex(x + 1, z),
                        pool.vertex(x, z + 1), pool.vertex(x + 1, z + 1),
                    ].map { $0 - origin + lift }
                    add(pool.tile(x, z), corners, bias: bias)
                }
            }
        }
        for stain in effects.stains {
            let point = stain.point - origin + [0, 0.003, 0]
            var radius = stain.radius
            if !programmable {
                let fade = fog ? max(0, min(1, (12 - simd_distance(point, eye)) / 9)) : 1
                radius *= sqrt(fade * Float(stain.intensity) / 128)
            }
            let z = V(0, 0, radius)
            add(stain.tile, top: point - z, bottom: point + z, across: V(radius, 0, 0))
        }
        for sprite in sprites {
            var point = sprite.point - origin
            var radius = sprite.radius
            if !sprite.smoke {
                let toEye = eye - point
                point += toEye / max(1, simd_length(toEye)) * sprite.pull
                if !programmable {
                    let fade = fog ? max(0, min(1, (12 - simd_distance(point, eye)) / 9)) : 1
                    radius *= sqrt(fade * sprite.opacity)
                }
            }
            add(sprite.tile, top: point + up * radius, bottom: point - up * radius, across: right * radius)
        }
        for puff in effects.fumes {
            let point = puff.point - origin, across = right * puff.radius, high = up * puff.radius
            add(
                puff.tile,
                [point + high - across, point + high + across, point - high - across, point - high + across],
                bias: puff.recess)
        }
        // addPrim prepends entries in an eight-unit Q8 depth bucket.
        let ordered = packets.reversed().sorted { Int($0.distance * 32) > Int($1.distance * 32) }
        self.packets = ordered
        if programmable {
            show(ordered, view: view, fog: fog, bodies: bodies)
        } else {
            showApart(ordered, fog: fog)
        }
    }

    /// What the last update draws on a ray in a dark map, from the back to the front.
    func layers(on ray: LampOcclusion.Ray) -> [WhitePixel.Layer] {
        packets.compactMap { packet in
            guard let place = packet.texel(on: ray),
                let texel = WhitePixel.texel(atlas.rgba, width: atlas.atlasWidth, at: place)
            else { return nil }

            let paint: WhitePixel.Paint =
                switch packet.tile.kind {
                case .flash: .adds(WhitePixel.modulated(texel, by: Self.nightFlash))
                case .smoke: .adds(WhitePixel.modulated(texel, by: (smokeTint &* packet.tile.intensity) &>> 7))
                case .blood, .stain:
                    .subtracts(WhitePixel.modulated(texel, by: SIMD3(repeating: packet.tile.intensity)))
                }
            return WhitePixel.Layer(depth: packet.distance, paint: paint)
        }
    }

    private func show(_ packets: [Quad], view: CameraView, fog: Bool, bodies: [V]) {
        let nearest = bodies.min { view.depth(of: $0) < view.depth(of: $1) }
        let limit = nearest.map { view.depth(of: $0) } ?? -.infinity
        let behind = Self.vertices(of: packets.filter { $0.distance >= limit }, fog: fog, programmable: true)
        let before = Self.vertices(of: packets.filter { $0.distance < limit }, fog: fog, programmable: true)
        light.mesh.mutateVertices { $0 = behind }

        guard let nearest, !before.isEmpty else {
            front.mesh.mutateVertices { $0 = [] }
            return
        }

        // The engine sorts by the middle of these bounds, and they have to hold every vertex.
        let way = view.eye - nearest
        let middle = nearest + way * min(1, Self.lead / max(simd_length(way), .leastNormalMagnitude))
        let reach = before.reduce(V.zero) {
            simd_max($0, simd_abs(V($1.position.x, $1.position.y, $1.position.z) - middle))
        }
        let low = middle - reach, high = middle + reach
        let bounds = AxisAlignedBoundingBox(min: Vector3(low.x, low.y, low.z), max: Vector3(high.x, high.y, high.z))
        front.mesh.mutateVertices(conservativeBounds: bounds) { $0 = before }
    }

    /// Additive and alpha materials, for GPUs that cannot read the target.
    private func showApart(_ packets: [Quad], fog: Bool) {
        let adds = { (packet: Quad) in packet.tile.kind == .flash || packet.tile.kind == .smoke }
        let bright = Self.vertices(of: packets.filter(adds), fog: fog, programmable: false)
        let dark = Self.vertices(of: packets.filter { !adds($0) }, fog: fog, programmable: false)
        light.mesh.mutateVertices { $0 = bright }
        blood.mesh.mutateVertices { $0 = dark }
    }

    private static func vertices(of packets: [Quad], fog: Bool, programmable: Bool) -> [Vertex] {
        var vertices = [Vertex]()
        vertices.reserveCapacity(packets.count * 6)
        for packet in packets { packet.append(to: &vertices, fog: fog, programmable: programmable) }
        return vertices
    }
}
