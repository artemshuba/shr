import AtomicBase
import Foundation
import SHCore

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

/// Atomic runtime and camera shared by game-specific scene adapters.
@MainActor
public final class RenderStage {
    public let runtime: SceneRuntime
    public let scene = AtomicBase.Scene()
    public let camera: Node
    /// The size of the last picture without a window.
    private var imageSize: CGSize?

    /// The size of the picture, in pixels.
    public var pictureSize: SIMD2<Int> {
        let size = imageSize ?? runtime.renderLoop.drawableSize
        return [Int(size.width), Int(size.height)]
    }

    public init(tick: @escaping @MainActor (Double) -> Void) throws {
        // One brief muzzle flash casts shadows at a time. Atomic's default budget would allocate 96 MB for it.
        let shadows = RendererShadowSettings(maxPointShadowLights: 1, pointShadowCubeSize: 512)
        runtime = try SceneRuntime(
            renderer: MetalRenderer(configuration: RenderConfiguration(shadowSettings: shadows)))
        if let metal = runtime.renderer as? MetalRenderer {
            // Keep the main thread available for input while Metal waits for a drawable.
            metal.postponesBusyFrames = true
        }
        runtime.renderLoop.updatesOncePerFrame = true
        runtime.renderLoop.appliesSceneRenderSettings = true
        scene.root.addComponent(FrameDriver(tick: tick))
        scene.environment.background = .color(Vector3(0.165, 0.18, 0.19))
        scene.renderSettings.bloom.isEnabled = false
        camera = scene.addCamera(position: Vector3(0,0,4), lookAt: .zero, fov: 34, near: 0.01)
        runtime.setScene(scene)
    }

    public func present(camera pose: CameraPose, origin: SIMD3<Float>, fov: Float) {
        let view = CameraView(pose, origin: origin)
        let p = view.eye, target = p + view.forward
        if let lens = camera.getComponent(CameraComponent.self), lens.fieldOfViewDegrees != fov {
            lens.fieldOfViewDegrees = fov
        }
        camera.position = Vector3(p.x, p.y, p.z)
        camera.lookAt(
            target: Vector3(target.x, target.y, target.z), up: Vector3(view.up.x, view.up.y, view.up.z))
        runtime.requestRender()
    }

    public func renderImage(size: CGSize, shaderTime: Float? = nil) async -> RenderedImage? {
        imageSize = size
        runtime.renderer.applySceneRenderSettings(scene.renderSettings)
        return await runtime.renderer.renderImage(scene: scene, camera: camera, size: size,
            options: RenderImageOptions(shaderTimeOverride: shaderTime))
    }
}
