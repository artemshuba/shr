import AtomicBase
import CoreGraphics
import SHCore
import Foundation
import Metal
import simd

public enum FogMode: String, Codable, Sendable {
    case original, layered, off
}

/// One static mesh adds drifting world-space patches to the street's distance haze.
@MainActor
public final class FogParticles {
    public enum FogError: Error { case unavailable }

    /// Whether the patches are drawn while they are attached.
    public var isVisible: Bool {
        get { node.isVisible }
        set { if node.isVisible != newValue { node.isVisible = newValue } }
    }

    private let node = Node(name: "Drifting fog")
    private let material: ShaderMaterial
    private let cloudTexture: TextureReference

    public init(renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let library = try renderer.device.makeLibrary(source: header + "\n" + Self.source, options: nil)
        let id = "shengine.street.fogParticles"
        try renderer.registerShaderMaterial(MetalShaderMaterialDefinition(
            shaderID: id, fragmentFunctionName: "fog_patch", vertexFunctionName: "fog_wind", library: library))
        cloudTexture = .generated(Self.cloud(), colorEncoding: .linear)
        material = ShaderMaterial(shaderID: id,
                                  fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        let part = MeshComponent(mesh: Self.patches())
        part.material = material
        // The vertex shader wraps centres about the eye. Parent to the camera
        // so the CPU's conservative bounds also follow it on long walks.
        part.boundsPadding = 32
        part.castsShadows = false
        node.addComponent(part)
    }

    public func prepareStreet(barriers: [StreetBarrier], origin: SIMD3<Float>) throws {
        // Keep the drift clear of walls and posts, including in passes
        // that cannot sample the scene depth.
        let side = 512
        let originXZ = SIMD2(origin.x, origin.z)
        var lo = originXZ, hi = originXZ
        for wall in barriers {
            lo = simd_min(lo, simd_min(wall.start, wall.end) - wall.radius)
            hi = simd_max(hi, simd_max(wall.start, wall.end) + wall.radius)
        }
        let center = (lo + hi) * 0.5
        let span = (hi - lo).max() + 4
        let scale = Float(side) / span
        var rgba = [UInt8](repeating: 255, count: side*side*4)
        try rgba.withUnsafeMutableBytes { pixels in
            guard let context = CGContext(data: pixels.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side*4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw FogError.unavailable }
            context.setLineCap(.round)
            func pixel(_ p: SIMD2<Float>) -> CGPoint {
                let v = (p - center) * scale + Float(side/2)
                return CGPoint(x: CGFloat(v.x), y: CGFloat(v.y))
            }
            // Draw the broadest penumbra first, then the solid footprints.
            for i in (0...5).reversed() {
                let value = CGFloat(i) / 6
                context.setStrokeColor(gray: value, alpha: 1)
                for wall in barriers where wall.height > 0.4 {
                    let radius = CGFloat(wall.radius + 0.48) + value * 1.15
                    context.setLineWidth(radius * 2 * CGFloat(scale))
                    if wall.start == wall.end {
                        let dot = CGRect(origin: pixel(wall.start), size: .zero)
                        let r = radius * CGFloat(scale)
                        context.setFillColor(gray: value, alpha: 1)
                        context.fillEllipse(in: dot.insetBy(dx: -r, dy: -r))
                    } else {
                        context.move(to: pixel(wall.start))
                        context.addLine(to: pixel(wall.end))
                        context.strokePath()
                    }
                }
            }
        }
        let mask = TextureAsset(width: side, height: side, bytes: rgba)
        material.textures = [cloudTexture, .generated(mask, colorEncoding: .linear)]
        let offset = (originXZ - center) / span + 0.5
        material.parameters.vector1 = SIMD4(offset.x, offset.y, 1/span, 0)
    }

    public func detach() {
        node.removeFromParent()
    }

    public func attach(to camera: Node, tint: SIMD3<Float>) {
        setTint(tint)
        camera.addChild(node)
    }

    public func setTint(_ tint: SIMD3<Float>) {
        // All patches in a scene share one tint, so their alpha blends commute.
        material.parameters.vector0 = SIMD4(tint, 1)
    }

    /// Stratify the seeds to keep neighbouring streets similarly populated.
    /// Each patch retains its phase, scale and drift as the camera moves.
    private static func patches() -> Mesh {
        var seed: UInt32 = 1514
        func unit() -> Float {
            seed = seed &* 1664525 &+ 1013904223
            return Float(seed >> 8) / 16777216
        }
        let corners: [Vector2] = [Vector2(-1,-1), Vector2(1,-1), Vector2(-1,1),
                                  Vector2(-1,1), Vector2(1,-1), Vector2(1,1)]
        var vertices = [Vertex]()
        for i in 0..<512 {
            let origin = Vector3((Float(i % 8) + unit()) * 4,
                                 (Float(i / 64) + unit()) * 1.75,
                                 (Float((i / 8) % 8) + unit()) * 4)
            let variation = Vector3(unit(), unit(), unit())
            for corner in corners {
                vertices.append(Vertex(position: origin, color: variation, uv: corner))
            }
        }
        return Mesh(vertices: vertices)
    }

    /// Periodic, domain-warped value noise. The red channel is the opacity
    /// mask. Only this small tile is built on demand, never a 3D field.
    private static func cloud() -> TextureAsset {
        let side = 128
        func noise(_ p: SIMD2<Float>, _ cells: Int) -> Float {
            let q = p * Float(cells)
            let x = Int(floor(q.x)), y = Int(floor(q.y))
            func hash(_ x: Int, _ y: Int) -> Float {
                let key = (x & (cells-1)) + 127 * (y & (cells-1))
                var h = UInt32(key) &* 0x9e3779b9
                h = (h ^ (h >> 16)) &* 0x7feb352d
                return Float(h >> 8) / 16777216
            }
            let f = q - SIMD2(Float(x), Float(y))
            let t = f*f*(3 - 2*f)
            let a = hash(x,y) * (1-t.x) + hash(x+1,y) * t.x
            let b = hash(x,y+1) * (1-t.x) + hash(x+1,y+1) * t.x
            return a * (1-t.y) + b * t.y
        }
        var rgba = [UInt8]()
        rgba.reserveCapacity(side*side*4)
        for y in 0..<side {
            for x in 0..<side {
                let p = SIMD2(Float(x), Float(y)) / Float(side)
                let w = SIMD2(noise(p, 4), noise(p + 0.32, 8))
                let q = p + (w - 0.5) * 0.16
                let base = 0.48 * noise(q,4) + 0.28 * noise(q,8)
                let detail = 0.16 * noise(q,16) + 0.08 * noise(q,32)
                let value = UInt8(clamping: Int((base + detail - 0.24) * 495))
                rgba += [value, value, value, 255]
            }
        }
        return TextureAsset(width: side, height: side, bytes: rgba)
    }

    private static let source = """
    struct FogSeed {
        float3 origin [[attribute(0)]];
        float3 variation [[attribute(1)]];
        float2 corner [[attribute(3)]];
    };

    vertex ShaderMaterialVertex fog_wind(FogSeed seed [[stage_in]],
                                         constant ShaderMaterialFrame& frame [[buffer(1)]]) {
        ShaderMaterialVertex out = {};
        float t = frame.cameraPositionAndTime.w;
        float2 corner = seed.corner;
        float3 v = seed.variation;
        float4x4 rows = transpose(frame.viewProj);

        // A common wind with slowly changing direction, plus independent
        // rotation, lift and drift. Wrap only outside the visible region.
        float phase = v.x * 6.283185f;
        float3 wind = float3(0.34f*t + 1.3f*sin(0.21f*t), 0, 0.12f*t + 1.9f*sin(0.15f*t));
        float3 p = seed.origin + wind * (0.72f + 0.53f*v.y);
        p.y += 0.48f*sin(phase + 0.32f*t);
        p.z += 0.55f*cos(phase + 0.29f*t);
        float3 eye = frame.cameraPositionAndTime.xyz;
        float3 span = float3(32,14,32);
        float3 delta = p - eye;
        delta -= span * round(delta/span);
        float d = length(delta);
        float fade = smoothstep(3.35f, 6.3f, d) * (1 - smoothstep(12.0f,16.0f,d));
        fade *= 1 - smoothstep(4.5f,7.0f,abs(delta.y));
        // Avoid near-plane flashes as a large patch passes beside the lens.
        fade *= smoothstep(1.0f, 3.4f, dot(rows[3].xyz, delta));
        float height = eye.y + delta.y;
        float low = 1 - smoothstep(0.2f, 3.2f, height);
        float size = 2.15f + 1.45f*v.z;
        float2 offset = corner * size * float2(1.0f, 0.72f - 0.25f*low);
        float3 right = normalize(rows[0].xyz), up = normalize(rows[1].xyz);
        float3 world = eye + delta + right*offset.x + up*offset.y;
        out.worldPos = world;
        out.position = frame.viewProj * float4(world,1);
        if (fade <= 0.0f || height + size <= 0.16f) {
            out.position = float4(0,0,-1,1);
        }
        float angle = phase + (v.y - 0.5f)*0.20f*t;
        float2 r = float2(cos(angle),sin(angle));
        float2 rotated = float2(dot(corner,r),dot(corner,float2(-r.y,r.x)));
        out.uv = v.xy + rotated * 0.55f + float2(0.021f, -0.013f)*t;
        out.uv1 = corner;
        float gust = 0.92f + 0.16f*sin(t*0.44f + phase);
        out.color.x = fade * gust * (0.17f + low*0.09f);
        return out;
    }

    fragment float4 fog_patch(ShaderMaterialVertex in [[stage_in]],
                              constant ShaderMaterialFrame& frame [[buffer(1)]],
                              constant ShaderMaterialParameters& params [[buffer(5)]],
                              texture2d<half> cloud [[texture(18)]],
                              texture2d<half> clearance [[texture(19)]],
                              depth2d<float> sceneDepth [[texture(32)]]) {
        constexpr sampler tile(coord::normalized, address::repeat, filter::linear);
        half edge = saturate(1.0h - half(dot(in.uv1,in.uv1)));
        half opacity = cloud.sample(tile,in.uv).r * edge * edge * half(in.color.x);
        constexpr sampler street(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = in.worldPos.xz * params.vector1.z + params.vector1.xy;
        opacity *= clearance.sample(street,uv).r * half(smoothstep(0.16f, 0.95f, in.worldPos.y));
        // The collision footprint misses details like steps and railings.
        // Fade the last metre before the visible surface on the same ray.
        float d = distance(in.worldPos, frame.cameraPositionAndTime.xyz);
        float surface = atomic_scene_distance_behind(in.position, sceneDepth, frame, d + 1.0f);
        opacity *= half(smoothstep(0.0f, 1.0f, surface - d));
        return float4(atomic_invert_view_transform(params.vector0.rgb,frame),float(opacity));
    }
    """
}
