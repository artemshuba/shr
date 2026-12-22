import SwiftUI
import SHRGame
import AtomicBase
import DiscKit
import AppKit
import simd

/// Runs just before Atomic submits the scene, once per display update.
@MainActor
private final class FrameDriver: Component {
    weak var node: Node?
    let tick: @MainActor (Double) -> Void

    init(tick: @escaping @MainActor (Double) -> Void) {
        self.tick = tick
    }

    func update(deltaTime: Float) {
        tick(Double(deltaTime))
    }
}

@MainActor
package final class Stage {
    private let runtime: SceneRuntime
    private let scene = AtomicBase.Scene()
    private let camera: Node
    private let component: MeshComponent
    private var foliage: (MapScene.Foliage, MeshComponent)?
    private var lastAngles: SIMD2<Float>?
    private var mapNode: Node?
    private var shadowNode: Node?
    private var center = SIMD3<Float>.zero
    private var scale: Float = 1

    package init(tick: @escaping @MainActor (Double) -> Void) throws {
        runtime = try SceneRuntime()
        runtime.renderLoop.updatesOncePerFrame = true
        runtime.renderLoop.appliesSceneRenderSettings = true
        scene.root.addComponent(FrameDriver(tick: tick))
        scene.environment.background = .color(Vector3(0.165, 0.18, 0.19))
        scene.renderSettings.bloom.isEnabled = false
        scene.renderSettings.shadow.isEnabled = false
        camera = scene.addCamera(position: Vector3(0,0,4), lookAt: .zero, fov: 34, near: 0.01)
        component = MeshComponent(mesh: Mesh(vertices: []))
        let node = Node(name: "Character")
        node.addComponent(component)
        scene.root.addChild(node)
        runtime.setScene(scene)
    }

    package func viewport(continuous: Bool) -> some View {
        SceneView(runtime: runtime, renderingMode: continuous ? .continuous : .onDemand)
            .onAppear { self.runtime.requestRender() }
    }

    package func install(_ model: CharacterModel) {
        mapNode?.removeFromParent()
        mapNode = nil
        shadowNode = nil
        foliage = nil
        camera.getComponent(CameraComponent.self)?.fieldOfViewDegrees = 34
        scene.renderSettings.fog.isEnabled = false
        scene.environment.background = .color(Vector3(0.165, 0.18, 0.19))
        installMesh(model)
    }

    private func installMesh(_ model: CharacterModel) {
        let atlas = model.atlas
        let image = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
        component.material = TextureMaterial(diffuse: .generated(image), lightingEnabled: false,
                                             opacityThreshold: 0.4, cullMode: .none)
        component.mesh = Mesh(vertices: model.uvs.map {
            Vertex(position: .zero, color: Vector3(1,1,1), uv: Vector2($0.x,$0.y))
        })
    }

    package func pose(_ model: CharacterModel, sample: PoseSample, fit: Bool = false, inTick: Bool = false) {
        let positions = model.positions(sample: sample)
        if fit {
            let lo = positions.reduce(positions[0], simd_min)
            let hi = positions.reduce(positions[0], simd_max)
            center = (lo + hi) / 2
            scale = 2 / max(1, (hi - lo).max())
        }
        component.mesh.mutateVertices { vertices in
            for i in positions.indices {
                let v = (positions[i] - center) * scale
                vertices[i].position = Vector3(v.x,v.y,v.z)
            }
        }
        if !inTick { runtime.requestRender() }
    }

    package func orbit(yaw: Float, pitch: Float, zoom: Float) {
        let radius = 4 / zoom
        camera.position = Vector3(radius * sin(yaw) * cos(pitch), radius * sin(pitch),
                                  radius * cos(yaw) * cos(pitch))
        camera.lookAt(target: .zero)
        runtime.requestRender()
    }

    package func install(_ map: MapScene) {
        mapNode?.removeFromParent()
        shadowNode = nil
        component.mesh = Mesh(vertices: [])
        let root = Node(name: map.location.rawValue)
        for batch in map.batches {
            let atlas = batch.atlas
            let image = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
            // LM packets already have CCW winding after import. A street sign
            // has separate coplanar faces for its lettering and plain backing.
            let material = TextureMaterial(diffuse: .generated(image), lightingEnabled: false, usesVertexColor: true,
                                           opacityThreshold: 0.4, cullMode: .back)
            for (corners, bias) in [(batch.corners, MeshDepthBias.none), (batch.overlays, .decal)] where !corners.isEmpty {
                let node = Node(name: batch.texture)
                let mesh = Mesh(vertices: corners.map {
                    let v = $0.position
                    return Vertex(position: Vector3(v.x,v.y,v.z), color: Vector3(1.44,1.44,1.44), uv: Vector2($0.uv.x,$0.uv.y))
                })
                let part = MeshComponent(mesh: mesh)
                part.depthBias = bias
                part.material = material
                node.addComponent(part)
                root.addChild(node)
            }
        }
        foliage = nil
        lastAngles = nil
        if let layer = map.foliage {
            let node = Node(name: "Tree crowns")
            let a = layer.atlas
            let texture = TextureAsset(width: a.atlasWidth, height: a.atlasHeight, bytes: a.rgba)
            let vertices = layer.sprites.flatMap { _ in
                [0,1,2,2,1,3].map { i in
                    Vertex(position: .zero, color: Vector3(1,1,1), uv: Vector2(layer.uvs[i].x, layer.uvs[i].y))
                }
            }
            let part = MeshComponent(mesh: Mesh(vertices: vertices))
            part.material = TextureMaterial(diffuse: .generated(texture), lightingEnabled: false,
                                            opacityThreshold: 0.45, cullMode: .none)
            node.addComponent(part)
            root.addChild(node)
            foliage = (layer, part)
        }
        scene.root.addChild(root)
        mapNode = root
        // Background takes display RGB. Fog is blended in linear light.
        scene.environment.background = .color(Vector3(0.792, 0.802, 0.815))
        scene.renderSettings.fog = RendererFogSettings(color: Vector3(0.59, 0.61, 0.63),
                                                       density: 0.045, startDistance: 3)
    }

    private func showPlayer(_ model: CharacterModel?) {
        shadowNode?.removeFromParent()
        shadowNode = nil
        guard let model else {
            component.mesh = Mesh(vertices: [])
            return
        }
        installMesh(model)
        // Soft contact shadow for the unlit PS1 street materials.
        var pixels = [UInt8]()
        for y in 0..<32 {
            for x in 0..<32 {
                let u = (Float(x)-15.5)/15.5, v = (Float(y)-15.5)/15.5
                let t = max(0, 1-u*u-v*v)
                pixels += [0,0,0,UInt8(185*t*t)]
            }
        }
        let image = TextureAsset(width: 32, height: 32, bytes: pixels)
        let corners: [SIMD2<Float>] = [[0,0],[1,0],[0,1],[0,1],[1,0],[1,1]]
        let mesh = Mesh(vertices: corners.map {
            Vertex(position: Vector3(($0.x-0.5)*1.24,0,($0.y-0.5)*1.24), color: Vector3(1,1,1), uv: Vector2($0.x,$0.y))
        })
        let part = MeshComponent(mesh: mesh)
        part.material = TextureMaterial(diffuse: .generated(image), lightingEnabled: false,
                                        blendMode: .alphaBlend, cullMode: .none)
        part.depthBias = .decal
        let node = Node(name: "Contact shadow")
        node.addComponent(part)
        mapNode?.addChild(node)
        shadowNode = node
    }

    private func posePlayer(_ player: TownPlayer, model: CharacterModel) {
        let positions = model.positions(sample: player.sample, from: player.previous, blend: player.blend)
        let center = player.position
        let c = cos(player.yaw), s = sin(player.yaw)
        // ILM and IPD both use 256 units per metre. Keep the pelvis motion
        // relative to the floor, without refitting each pose to the camera.
        component.mesh.mutateVertices { vertices in
            for i in positions.indices {
                let v = positions[i] / 256
                vertices[i].position = Vector3(center.x + c*v.x - s*v.z, center.y + 0.97 + v.y,
                                               center.z + s*v.x + c*v.z)
            }
        }
        shadowNode?.position = Vector3(center.x, center.y + 0.004, center.z)
    }

    package func render(camera pose: CameraPose, fov: Float, fog: Bool, player: TownPlayer?, hero: CharacterModel) {
        if let player {
            if shadowNode == nil { showPlayer(hero) }
            posePlayer(player, model: hero)
        } else if shadowNode != nil {
            showPlayer(nil)
        }
        let p = pose.position, yaw = pose.yaw, pitch = pose.pitch
        if let (layer, part) = foliage, lastAngles != SIMD2(yaw, pitch) {
            lastAngles = SIMD2(yaw, pitch)
            let right = SIMD3<Float>(cos(yaw), 0, sin(yaw))
            let up = SIMD3<Float>(sin(yaw)*sin(pitch), cos(pitch), -cos(yaw)*sin(pitch))
            part.mesh.mutateVertices { vertices in
                for (i, sprite) in layer.sprites.enumerated() {
                    let x = right * sprite.halfWidth, y = up * sprite.halfHeight
                    for (k, offset) in [y,x,-x,-x,x,-y].enumerated() {
                        let v = sprite.center + offset
                        vertices[i*6+k].position = Vector3(v.x,v.y,v.z)
                    }
                }
            }
        }
        if scene.renderSettings.fog.isEnabled != fog { scene.renderSettings.fog.isEnabled = fog }
        if let lens = camera.getComponent(CameraComponent.self), lens.fieldOfViewDegrees != fov {
            lens.fieldOfViewDegrees = fov
        }
        camera.position = Vector3(p.x, p.y, p.z)
        camera.lookAt(target: Vector3(p.x + sin(yaw)*cos(pitch), p.y - sin(pitch), p.z - cos(yaw)*cos(pitch)))
        runtime.requestRender()
    }

    package func snapshot(to url: URL) async throws {
        runtime.renderer.applySceneRenderSettings(scene.renderSettings)
        guard let image = await runtime.renderer.renderImage(scene: scene, camera: camera,
            size: mapNode == nil ? CGSize(width: 720, height: 800) : CGSize(width: 1280, height: 800), supersampleFactor: 1),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: image.width,
                pixelsHigh: image.height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: image.width * 4, bitsPerPixel: 32),
              let data = rep.bitmapData else { throw CocoaError(.fileWriteUnknown) }
        image.rgba8Pixels.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress { data.update(from: base, count: ptr.count) }
        }
        try rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
