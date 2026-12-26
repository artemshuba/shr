import SH1Assets
import SH1Game
import SHCore
import simd

/// Finds whether anything covers the flashlight. The original draws a white pixel there and reads it back.
struct LampOcclusion {
    /// A character in the pose of the frame.
    struct Body {
        /// Nobody reaches further from their root joint.
        private static let reach: Float = 3

        let skin: CharacterSkin
        let atlas: Atlas
        let pose: CharacterPose
        let position: SIMD3<Float>
        let yaw: Float
        /// How much of a body that subtracts its texture is gone. `nil` for a body that covers what is behind it.
        let fade: Float?
        /// The faces that add their texture instead.
        var glow: CharacterSkin?

        /// The faces on a ray that subtract something from the picture or add to it. `light` gives the light of a
        /// joint's origin.
        func layers(
            on ray: Ray, light: (SIMD3<Float>) -> NightBodyLight
        ) -> [WhitePixel.Layer] {
            let added = glow.map { layers(of: $0, on: ray, share: 1, light: light) { .adds($0) } } ?? []
            guard let fade else { return added }

            return added + layers(of: skin, on: ray, share: 1 - fade, light: light) { .subtracts($0) }
        }

        /// - Parameter share: How much of the skin is there.
        private func layers(
            of skin: CharacterSkin, on ray: Ray, share: Float, light: (SIMD3<Float>) -> NightBodyLight,
            paint: (SIMD3<Int>) -> WhitePixel.Paint
        ) -> [WhitePixel.Layer] {
            faces(of: skin, on: ray, frontOnly: true).map { face in
                let colors = face.corners.map { corner -> SIMD3<Float> in
                    let joint = pose.joints[corner.joint], origin = place(joint.columns.3)
                    let normal = joint * SIMD4(corner.normal, 0)
                    return light(origin).color(normal: simd_normalize(turn.act([normal.x, normal.y, normal.z])))
                }
                // Eight bits, less the mean of the dither, to five.
                let color = simd_min(
                    face.crossing.blend(colors) * share * 8 * SIMD3<Float>(face.texel), [255, 255, 255])
                let shade = SIMD3<Int>(simd_max(color - 0.5, .zero) / 8, rounding: .down)
                return WhitePixel.Layer(depth: face.crossing.distance * ray.depth, paint: paint(shade))
            }
        }

        fileprivate func covers(_ ray: Ray) -> Bool {
            fade == nil && !faces(of: skin, on: ray, frontOnly: false).isEmpty
        }

        private typealias Face = (corners: ArraySlice<CharacterSkin.Corner>, crossing: RayCrossing, texel: SIMD3<Int>)

        /// From the body's space, where the joints are.
        private var turn: simd_quatf { simd_quatf(angle: -yaw, axis: [0, 1, 0]) }

        private func place(_ point: SIMD4<Float>) -> SIMD3<Float> { position + turn.act([point.x, point.y, point.z]) }

        /// The faces that the ray meets outside the holes of their texture.
        private func faces(of skin: CharacterSkin, on ray: Ray, frontOnly: Bool) -> [Face] {
            // The joints of an enemy may already be in the street's space, so the position alone says nothing.
            guard let root = pose.joints.first.map({ place($0.columns.3) }) else { return [] }

            let nearest = simd_clamp(simd_dot(root - ray.eye, ray.way) / simd_length_squared(ray.way), 0, 1)
            guard simd_distance(ray.eye + ray.way * nearest, root) < Self.reach else { return [] }

            let back = turn.inverse, eye = back.act(ray.eye - position), way = back.act(ray.way)
            return skin.parts.filter { $0.variant.map(pose.variants.contains) ?? true }.flatMap { part in
                let points = part.corners.map { corner -> SIMD3<Float> in
                    let point = pose.joints[corner.joint] * SIMD4(corner.point, 1)
                    return [point.x, point.y, point.z]
                }
                return stride(from: 0, to: points.count, by: 3).compactMap { first -> Face? in
                    guard let crossing = RayCrossing(points[first..<(first + 3)], from: eye, along: way),
                        crossing.isFront || !frontOnly
                    else { return nil }

                    let corners = part.corners[first..<(first + 3)]
                    let uv = crossing.blend(corners.map(\.uv))
                    return WhitePixel.texel(atlas.rgba, width: atlas.atlasWidth, at: atlas.texel(at: uv))
                        .map { (corners, crossing, $0) }
                }
            }
        }
    }

    /// The way from the eye to the lamp.
    struct Ray {
        /// It ends this far before the lamp. The original compares steps of 1/32 m.
        private static let gap: Float = 1 / 32

        let eye, way: SIMD3<Float>
        /// Of its end, from the eye in metres.
        let depth: Float

        /// - Returns: `nil` if the eye touches the lamp.
        init?(to point: SIMD3<Float>, view: CameraView) {
            let ray = point - view.eye, length = simd_length(ray)
            guard length > Self.gap else { return nil }

            eye = view.eye
            way = ray * (1 - Self.gap / length)
            depth = view.turn(way).z
        }
    }

    /// A part of the map that the game moves, with its corners around its own origin.
    private struct Solid {
        let shape: StreetRay
        /// No corner is further from the origin, in metres.
        let reach: Float

        init(_ prop: MapProp) {
            shape = StreetRay(prop.batches)
            reach = prop.batches.flatMap(\.corners).map { simd_length($0.position) }.max() ?? 0
        }

        /// - Parameter origin: Where the space of the ray begins on the street.
        func covers(_ ray: Ray, at part: MovingPart, origin: SIMD3<Float>) -> Bool {
            let start = ray.eye + origin - part.position
            let nearest = simd_clamp(-simd_dot(start, ray.way) / simd_length_squared(ray.way), 0, 1)
            guard simd_length(start + ray.way * nearest) < reach else { return false }

            let back = part.rotation.inverse
            return shape.first(from: back.act(start), along: back.act(ray.way)) != nil
        }
    }

    /// The effects as they are in the picture.
    struct Effects {
        var particles: CombatParticles?
        var beams: BeamMesh?
        var snow: Snowfall?
    }

    private let street: StreetRay
    private let solids: [MapProp.Kind: Solid]
    private let crowns: MapScene.Foliage?
    private let origin: SIMD3<Float>

    /// - Parameter origin: Where the renderer's space begins on the street.
    init(street: MapScene, origin: SIMD3<Float>) {
        self.street = StreetRay(street.batches)
        solids = Dictionary(
            uniqueKeysWithValues: street.props.filter { !$0.kind.isPlaced }.map { ($0.kind, Solid($0)) })
        crowns = street.foliage
        self.origin = origin
    }

    /// - Parameter objects: What the functions of the map have put into it, in the space of the street.
    @MainActor func hides(
        _ lamp: NightStreet.Lamp, light: LightEnvironment, view: CameraView, bodies: [Body],
        moving parts: [MovingPart] = [], objects: [StreetRay] = [], effects: Effects
    ) -> Bool {
        guard let ray = Ray(to: lamp.position, view: view) else { return false }

        // No light of the night makes these white on the side that looks away from the lamp.
        if bodies.contains(where: { $0.covers(ray) })
            || ([street] + objects).contains(where: { $0.first(from: ray.eye + origin, along: ray.way) != nil })
            || parts.contains(where: { solids[$0.kind]?.covers(ray, at: $0, origin: origin) == true })
            || crownCovers(ray, view: view)
        {
            return true
        }

        var layers = bodies.flatMap { body in
            body.layers(on: ray) { bone in
                NightBodyLight(light, lamp: lamp, origin: bone, depth: view.depth(of: bone))
            }
        }
        layers += effects.beams?.layers(on: ray) ?? []
        layers += effects.particles?.layers(on: ray) ?? []
        guard layers.contains(where: \.paint.changesWhite) else { return false }

        // Snow in front of faint blood brings the white back.
        layers += effects.snow?.layers(on: ray, view: view) ?? []
        return !WhitePixel.staysWhite(under: layers)
    }

    /// The crowns are diamonds that face the camera. Their pictures have holes.
    private func crownCovers(_ ray: Ray, view: CameraView) -> Bool {
        guard let crowns, ray.depth > 0 else { return false }

        let eye = ray.eye + origin
        return crowns.sprites.contains { sprite in
            let middle = sprite.foot + view.pictureUp * sprite.halfHeight
            let share = view.turn(middle - eye).z / ray.depth
            guard (0...1).contains(share) else { return false }

            let offset = eye + ray.way * share - middle, seen = view.turn(offset)
            let across = seen.x / sprite.halfWidth, up = seen.y / sprite.halfHeight
            guard abs(across) + abs(up) <= 1 else { return false }

            // The corners point up, right, left and down.
            let side = 1 - abs(up), uvs = crowns.uvs
            let uv = abs(up) * (up > 0 ? uvs[0] : uvs[3]) + (side + across) / 2 * uvs[1] + (side - across) / 2 * uvs[2]
            return crowns.atlas.isOpaque(at: uv)
        }
    }
}
