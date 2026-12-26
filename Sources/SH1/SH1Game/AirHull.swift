import SH1Assets

enum CombatSpace {
    static func world(_ native: SIMD3<Int>) -> SIMD3<Float> {
        SIMD3<Float>(native) * SIMD3<Float>(1, -1, -1) / 4096
    }

    static func native(_ world: SIMD3<Float>) -> SIMD3<Int> {
        SIMD3<Int>((world * SIMD3<Float>(4096, -4096, -4096)).rounded(.toNearestOrAwayFromZero))
    }
}

/// Hit tests use the nine animated body points. Wall tests temporarily
/// replace the outer cylinder and shift it along the direction of travel.
struct AirHull: Sendable {
    typealias Shape = AirFrames.Shape
    let shape: Shape
    let height, top, middle, radius, bottom, outer: Int

    init(pose: AirPose, position: SIMD3<Int>, shape: Shape, frames: AirFrames, scale: AirPose.Scale = .normal) {
        self.shape = shape
        let preset = frames.preset(shape, moving: false)
        outer = preset.radius
        if shape == .ignored {
            (height, top, middle, radius, bottom) = (0, 0, 0, 0, 0)
            return
        }
        var high = Int.max, low = Int.min, radial = 0
        for anchor in AirScreamerPoint.body {
            let p = pose[anchor] &- position
            high = min(high, p.y)
            low = max(low, p.y)
            radial = max(radial, ((p.x * p.x) >> 12) + ((p.z * p.z) >> 12))
        }
        middle = (low + high) / 2
        height = low + ((low - middle) >> 2)
        top = high + ((high - middle) >> 2)
        bottom = (preset.bottom * scale.rawValue) >> 12
        radius = ((CombatRoot.q12(radial) >> 1) * scale.rawValue) >> 12
    }

    func volume(at p: SIMD3<Int>) -> BodyVolume {
        BodyVolume(
            center: CombatSpace.world(p &+ [0, middle, 0]), bottom: -Float(p.y + height) / 4096,
            top: -Float(p.y + top) / 4096, radius: Float(radius) / 4096, baseY: -Float(p.y) / 4096)
    }

    func cylinder(at p: SIMD3<Int>) -> ActorCylinder {
        ActorCylinder(
            point: [Float(p.x) / 4096, -Float(p.z) / 4096], bottom: -Float(p.y + bottom) / 4096,
            top: -Float(p.y + top) / 4096, radius: Float(outer) / 4096, inner: volume(at: p))
    }

    func moving(at p: SIMD3<Int>, shape: Shape, speed: Int, yaw: Int, frames: AirFrames) -> ActorCylinder {
        let preset = frames.preset(shape, moving: true)
        let offset = speed == 0 ? 0 : max(0, preset.radius - 1638)
        let angle = speed < 0 ? yaw ^ 2048 : yaw
        let x = p.x + ((offset * CombatAngles.sine(angle)) >> 12)
        let z = p.z + ((offset * CombatAngles.sine(angle + 1024)) >> 12)
        return ActorCylinder(
            point: [Float(x) / 4096, -Float(z) / 4096], bottom: -Float(p.y + preset.bottom) / 4096,
            top: -Float(p.y + top) / 4096, radius: Float(speed == 0 ? preset.radius : 1638) / 4096,
            inner: volume(at: p))
    }
}

/// sharedFunc_800D7440 / 800D6A60. The wall query uses the offset
/// cylinder. The floor is sampled again under the unshifted actor.
struct AirStep: Sendable {
    typealias Vector = SIMD3<Int>
    let position, velocity, response: Vector
    let floor: Int
    let blocked, landed: Bool

    init(
        from start: Vector, offset: Vector, velocity: Vector, contact: CombatMove,
        shape: AirFrames.Shape, delta: Int, floorAt: (SIMD2<Int>) -> Int
    ) {
        var dx = contact.offset.x, dz = contact.offset.z
        let barrier = floorAt([start.x + dx, start.z + dz])
        if shape == .down ? barrier < start.y : (offset.y > 0 && barrier < start.y - 2048) {
            dx = 0
            dz = 0
        }
        blocked = contact.blocked || dx >> 4 != offset.x >> 4 || dz >> 4 != offset.z >> 4
        let x = start.x + dx, z = start.z + dz
        floor = floorAt([x, z])
        var y = start.y
        var output = velocity
        var result = Vector.zero
        if blocked {
            let inverse = 16777216 / max(1, delta)
            output.x = (dx * inverse) >> 12
            output.z = (dz * inverse) >> 12
            result.x = output.x - velocity.x
            result.z = output.z - velocity.z
        }
        if shape == .ignored {
            landed = false
            output.y = 0
        } else if start.y >= floor && contact.offset.y >= 0 {
            landed = false
            y = floor
            output.y = 0
        } else {
            y += contact.offset.y
            landed = y >= floor
            if landed {
                y = floor
                output.y = 0
                result.y = -velocity.y
            }
        }
        position = [x, y, z]
        self.velocity = output
        response = result
    }
}
