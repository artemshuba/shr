import SHCore
import Foundation
import simd

public struct CharacterModel: Sendable {
    struct Point: Sendable {
        let joint: Int
        let local: SIMD3<Float>
        /// The authored unit normal in the joint's space, pointing out of the surface.
        var normal = SIMD3<Float>.zero
    }

    /// Objects that the enemy's code hides on every update, by model.
    /// WorldGfx_CharaMeshSwap with StalkerVariantMesh_2 shows 06RHAND2 instead of 06RHAND.
    private static let hiddenObjects: [String: Set<Int>] = ["CLD2": [5]]
    /// Models with BlendMode_Additive in CHARA_FILE_INFOS: their semitransparent faces add to what is behind them.
    private static let additive: Set<String> = ["MTH", "MAR", "ICU"]
    /// Models that a scene draws solid at one time and transparent at another. The faces of all others tell it.
    private static let changing: Set<String> = ["BAR"]
    /// The joints whose faces have no thickness, by model: the wings of the Incubus.
    private static let sheets: [String: Set<Int>] = ["BOS": Set(11...16)]
    /// The place of `rootYOffset` in the header of the animations.
    private static let rootHeightOffset = 19
    private static let unitsPerMetre: Float = 256
    /// The objects of a model that take turns: Harry's six hands, Cybil's hands with and without the pistol, also in
    /// her last fight, and the closed and the open head of the Split Head. Dahlia and Kaufmann have hands with things
    /// in them.
    private static let handObjects = [
        "HERO": 17...22, "SIBYL": 18...21, "MSB": 0...3, "FAT": 17...34, "DARIA": 0...3, "KAU": 0...6,
    ]
    /// What the models that never hold what Harry does show by default. The Split Head keeps its head closed.
    private static let emptyHands: [String: Set<Int>] = [
        "SIBYL": [18, 20], "MSB": [0, 2], "FAT": Set(17...25), "DARIA": [0], "KAU": [0, 3],
    ]

    public let name, texturePath, motionPath: String
    public let atlas: Atlas
    let motion: Motion
    let points: [Point]
    let hands: [Int: Range<Int>]
    /// The corners of the faces that only add light, see ``glow``.
    private let glowing: [Range<Int>]
    /// The corners of the faces that stay solid when the whole model gets a blend mode. Their palette has no STP bits.
    private let solid: [Range<Int>]
    /// Every packet has the semitransparency bit, so the character only darkens what is behind it.
    /// A model with a few such faces is drawn opaque.
    package let translucent: Bool
    /// Every packet uses a palette with STP bits, so the fog darkens the model without lightening it.
    package let masked: Bool
    private let stance: HeroStance?
    public let uvs: [SIMD2<Float>]
    public var frameCount: Int { motion.frames }
    /// Metres from the ground to the origin of the skeleton. `Anim_BonesUpdate` lifts every key by it.
    package var rootHeight: Float { Float(motion.data.u8(Self.rootHeightOffset)) / 256 }
    public var jointCount: Int { motion.joints.count }
    public var triangles: Int { points.count / 3 }

    init(
        name: String, geometry d: Data, texture: Data, motion bytes: Data,
        texturePath: String, motionPath: String, attachment: Int? = nil,
        hiding hidden: Set<Int> = [], paletteOffset: Int = 0
    ) throws {
        self.name = name
        self.texturePath = texturePath
        self.motionPath = motionPath
        atlas = try Atlas(texture)
        motion = try Motion(bytes)
        try d.check(0, 20)
        let count = d.u32(8), table = d.u32(12), sequence = d.u32(16)
        guard d.u16(0) == 0x630, (1...128).contains(count) else { throw FormatError("Invalid ILM header.") }
        try d.check(table, count * 16)
        try d.check(sequence, count)
        var variants = [Int: Range<Int>]()
        var slots = [Point?](repeating: nil, count: 256)
        var normalSlots = [(joint: Int, direction: SIMD3<Float>)?](repeating: nil, count: 256)
        var corners = [Point](), coords = [SIMD2<Float>]()
        var translucent = !Self.changing.contains(name), masked = true, glowing = [Range<Int>](), solid = [Range<Int>]()
        for item in 0..<count {
            let id = d.u8(sequence + item)
            guard id < count else { throw FormatError("Invalid ILM object order.") }
            if hidden.contains(id) || Self.hiddenObjects[name]?.contains(id) == true { continue }

            let o = table + id * 16
            let label = String(decoding: d[o..<o + 8].prefix { $0 != 0 }, as: UTF8.self)
            guard let joint = attachment ?? Int(label.prefix(2)), motion.joints.indices.contains(joint) else {
                throw FormatError("Unknown joint for \(label).")
            }
            let base = d.u8(o + 9), normalBase = d.u8(o + 10), header = d.u32(o + 12)
            try d.check(header, 24)
            let faces = d.u8(header), vertices = d.u8(header + 1)
            let packets = d.u32(header + 4), xy = d.u32(header + 8), z = d.u32(header + 12)
            try d.check(xy, vertices * 4)
            try d.check(z, vertices * 2)
            try d.check(packets, faces * 20)
            guard base + vertices <= slots.count else { throw FormatError("ILM vertex overflow.") }
            // Later pieces reuse transformed vertices across joints. Preserve the
            // original bone assignment until its slot is explicitly overwritten.
            for i in 0..<vertices {
                let local = SIMD3(Float(d.i16(xy + i * 4)), Float(d.i16(xy + i * 4 + 2)), Float(d.i16(z + i * 2)))
                slots[base + i] = Point(joint: joint, local: local)
            }
            let normals = try MeshNormals(d, header: header).slots
            guard normalBase + normals.count <= normalSlots.count else { throw FormatError("ILM normal overflow.") }
            // Later pieces reuse these across joints too, together with the vertex.
            for (i, direction) in normals.enumerated() {
                normalSlots[normalBase + i] = (joint, direction)
            }
            let first = corners.count
            for i in 0..<faces {
                let p = packets + i * 20
                let palette = ((d.u16(p + 2) >> 6) & 511) + paletteOffset
                let isTranslucent = d.u16(p + 6) & 0x8000 != 0
                translucent = translucent && isTranslucent
                let indices = d[p + 15] == 255 ? [2, 1, 0] : [2, 1, 0, 1, 2, 3]
                if !atlas.maskedPalettes.contains(palette) {
                    masked = false
                    solid.append(corners.count..<corners.count + indices.count)
                }
                if isTranslucent && Self.additive.contains(name) {
                    glowing.append(corners.count..<corners.count + indices.count)
                }
                for corner in indices {
                    guard var point = slots[d.u8(p + 12 + corner)] else { throw FormatError("Missing ILM vertex.") }
                    // A corner's normal always belongs to its vertex's joint, so one bone can turn both.
                    guard let normal = normalSlots[d.u8(p + MeshNormals.packetSlots + corner)],
                        normal.joint == point.joint
                    else { throw FormatError("Missing ILM normal.") }
                    point.normal = normal.direction

                    let uv = p + [0, 4, 8, 10][corner]
                    corners.append(point)
                    coords.append(try atlas.uv(d.u8(uv), d.u8(uv + 1), palette))
                }
            }
            // Only one pair of them shows at a time, see `visibleHands`.
            if Self.handObjects[name]?.contains(id) == true { variants[id] = first..<corners.count }
        }
        hands = variants
        guard !corners.isEmpty else { throw FormatError("Empty ILM mesh.") }
        self.translucent = translucent
        self.glowing = glowing
        self.solid = solid
        self.masked = masked
        points = corners
        uvs = coords
        stance =
            name == "HERO" && motionPath == "ANIM/HB_BASE.ANM"
            ? HeroStance(motion: motion, points: corners) : nil
    }

    /// The mesh for the original light: the body, then each interchangeable hand on its own. It keeps the disc's normals.
    package var skin: CharacterSkin { skin(normals: points.map(\.normal)) }

    /// ``skin`` for a light that the port adds, which would show the wrong normals of the disc as spots.
    /// - Parameter sample: A pose of the body among those that it shows. The faces of its elbows and knees fit it best.
    package func litSkin(posed sample: PoseSample = PoseSample(frame: 0)) -> CharacterSkin {
        skin(normals: litNormals(posed: sample))
    }

    /// The faces that still cover the picture when the whole model gets a blend mode, such as the wings of the Incubus.
    /// Nil for a model without any.
    /// - Parameter sample: As in ``litSkin(posed:)``. Nil for the normals of the disc.
    package func solidSkin(posed sample: PoseSample?) -> CharacterSkin? {
        guard !solid.isEmpty else { return nil }

        let normals = sample.map(litNormals(posed:)) ?? points.map(\.normal)
        return CharacterSkin(jointCount: jointCount, parts: [.init(corners: corners(solid.joined(), normals: normals))])
    }

    package func groanerPose(sample: PoseSample, flex: Float) -> CharacterPose {
        CharacterPose(motion.pose(sample, groanerFlex: flex))
    }

    /// The pose ``positions(sample:from:blend:stabilizeIdle:story:headYaw:)`` measures.
    ///
    /// - Parameters:
    ///   - running: Closes both hands.
    ///   - raisesLighter: Turns the right arm and closes its hand.
    ///   - hands: The interchangeable hands to show, if a scene picks them.
    package func pose(
        sample: PoseSample, from previous: PoseSample? = nil, blend: Float = 1,
        stabilizeIdle: Bool = false, story: HeroKeys? = nil, headYaw: Float = 0, running: Bool = false,
        raisesLighter: Bool = false, hands: Set<Int>? = nil
    ) -> CharacterPose {
        CharacterPose(
            skeleton(
                sample: sample, from: previous, blend: blend, stabilizeIdle: stabilizeIdle,
                story: story, headYaw: headYaw, raisesLighter: raisesLighter),
            variants: hands ?? visibleHands(running: running, raisesLighter: raisesLighter))
    }

    /// The two hands shown with `weapon`. Player_AnimUpdate Switch0/Switch1, WorldGfx_HarryMeshSwap.
    ///
    /// One command sets both. Without a weapon it closes both fists for a run, and the right one for the lighter.
    func visibleHands(weapon: Weapon? = nil, running: Bool = false, raisesLighter: Bool = false) -> Set<Int> {
        if let hands = Self.emptyHands[name] { return hands }

        let left = running ? 18 : 17
        let right =
            switch weapon {
            case nil: running || raisesLighter ? 20 : 19
            case .pipe, .knife, .axe, .hammer, .katana, .chainsaw, .drill: 20
            case .handgun, .shotgun, .blaster: 21
            case .rifle: 22
            }
        return [left, right]
    }

    public func positions(frame: Int) -> [SIMD3<Float>] {
        positions(sample: PoseSample(frame: frame))
    }

    public func positions(
        sample: PoseSample, from previous: PoseSample? = nil, blend: Float = 1,
        stabilizeIdle: Bool = false, story: HeroKeys? = nil, headYaw: Float = 0
    ) -> [SIMD3<Float>] {
        vertices(
            pose: skeleton(
                sample: sample, from: previous, blend: blend, stabilizeIdle: stabilizeIdle,
                story: story, headYaw: headYaw))
    }

    func skeleton(
        sample: PoseSample, from previous: PoseSample?, blend: Float, stabilizeIdle: Bool,
        story: HeroKeys? = nil, headYaw: Float = 0, upper: WeaponLayer? = nil,
        mapBank: Data? = nil, raisesLighter: Bool = false
    ) -> [Transform] {
        var pose = motion.pose(
            sample, from: previous, blend: blend, rest: stabilizeIdle ? stance?.rest : nil,
            story: name == "HERO" ? story : nil, headYaw: name == "HERO" ? headYaw : 0, upper: upper,
            mapBank: mapBank, raisesLighter: raisesLighter)
        if stabilizeIdle {
            stance?.apply(to: &pose, motion: motion, sample: sample, previous: previous, blend: blend)
        }
        return pose
    }

    /// Where some of Harry's bones are in the world as he plays a pose there.
    ///
    /// - Parameter position: His feet, in metres on the axes of the renderer.
    package func bones(
        _ joints: [Int], sample: PoseSample, from previous: PoseSample?, blend: Float, story: HeroKeys?,
        position: SIMD3<Float>, yaw: Float
    ) -> [Int: BonePlace] {
        let pose = skeleton(sample: sample, from: previous, blend: blend, stabilizeIdle: true, story: story)
        let turn = simd_float3x3(simd_quatf(angle: yaw, axis: [0, 1, 0]))
        let origin = (position + [0, HeroStance.originHeight, 0]) * [1, -1, -1]
        return joints.reduce(into: [:]) { bones, joint in
            guard pose.indices.contains(joint) else { return }

            bones[joint] = BonePlace(
                axes: turn * pose[joint].basis, position: origin + turn * pose[joint].offset / Self.unitsPerMetre)
        }
    }

    func vertices(pose: [Transform], weapon: Weapon? = nil, running: Bool = false) -> [SIMD3<Float>] {
        var result = points.map { pose[$0.joint].point($0.local) * SIMD3<Float>(1, -1, -1) }
        // Keep UVs and vertex count fixed while swapping ILM submeshes.
        let visible = visibleHands(weapon: weapon, running: running)
        for (id, range) in hands where !visible.contains(id) {
            for i in range { result[i] = .zero }
        }
        return result
    }

    package var hasGlow: Bool { !glowing.isEmpty }
    /// Whether there is a ``solidSkin(posed:)``.
    package var hasSolidFaces: Bool { !solid.isEmpty }
    /// Whether nothing of the model covers the picture, so that ``skin`` is empty.
    package var isGlow: Bool { glowing.reduce(0) { $0 + $1.count } == points.count }
    /// The faces that only add light to the picture, such as wings. ``skin`` and ``litSkin(posed:)`` leave them out. Nil for a
    /// model without any.
    package var glow: CharacterSkin? {
        guard hasGlow else { return nil }

        let faces = corners(glowing.joined(), normals: points.map(\.normal))
        return CharacterSkin(jointCount: jointCount, parts: [.init(corners: faces)])
    }

    /// All other faces than those of ``solidSkin(posed:)``, for a scene that gives the whole model a blend mode.
    package var blendingSkin: CharacterSkin {
        let solid = Set(solid.joined()), faces = points.indices.filter { !solid.contains($0) }
        return CharacterSkin(
            jointCount: jointCount, parts: [.init(corners: corners(faces, normals: points.map(\.normal)))])
    }

    private func litNormals(posed sample: PoseSample) -> [SIMD3<Float>] {
        OutwardNormals(points, pose: motion.pose(sample), sheets: Self.sheets[name] ?? []).normals
    }

    private func skin(normals: [SIMD3<Float>]) -> CharacterSkin {
        let apart = Set(hands.values.joined()).union(glowing.joined())
        let body = corners(points.indices.filter { !apart.contains($0) }, normals: normals)
        let variants = hands.sorted { $0.key < $1.key }.map { id, range in
            CharacterSkin.Part(variant: id, corners: corners(range, normals: normals))
        }
        return CharacterSkin(jointCount: jointCount, parts: [.init(corners: body)] + variants)
    }

    private func corners(
        _ indices: some Sequence<Int>, normals: [SIMD3<Float>]
    ) -> [CharacterSkin.Corner] {
        indices.map { .init(joint: points[$0].joint, point: points[$0].local, normal: normals[$0], uv: uvs[$0]) }
    }
}
