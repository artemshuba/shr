import AtomicBase
import Foundation
@testable import SH1Assets
import SHCore
import SHRendering
import simd
import Testing

/// The meshes on screen against the vertices the game computes itself, on the disc's own models and motions.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
@MainActor func skinnedCharactersMatchTheirVertices() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let assets = try CombatAssets(disc)

    // Floating-point rigs: only the order of the same operations differs.
    let tolerance: Float = 2e-5
    for model in try [disc.model("HERO"), assets.hero, assets.dog] {
        let rig = SkinnedRig(model)
        for frame in stride(from: 0, to: model.frameCount - 1, by: 7) {
            let sample = PoseSample(frame: frame, next: frame + 1, fraction: 0.3)
            let expected = model.positions(sample: sample).map { $0 / 256 }
            #expect(try rig.distance(model.pose(sample: sample), to: expected) < tolerance, "\(model.name) \(frame)")
        }
    }
    for weapon in Weapon.allCases {
        let arm = assets[weapon]
        let hero = SkinnedRig(assets.hero), item = SkinnedRig(arm.model)
        for (frame, running) in [(503, false), (26, true)] {
            let sample = PoseSample(frame: frame), upper = PoseSample(frame: 570)
            let expected = arm.vertices(
                hero: assets.hero, locomotion: sample, from: nil, blend: 1, upper: upper,
                weight: 1, pitch: 0.2, yaw: 0.1, running: running)
            let pose = try #require(
                arm.pose(
                    hero: assets.hero, locomotion: sample, from: nil, blend: 1, upper: upper,
                    weight: 1, pitch: 0.2, yaw: 0.1, running: running))
            #expect(try hero.distance(pose, to: expected.hero.map { $0 / 256 }) < tolerance, "\(weapon)")
            #expect(try item.distance(pose, to: expected.item.map { $0 / 256 }) < tolerance, "\(weapon)")
        }
    }
    let death = PoseSample(frame: 690)
    #expect(
        try SkinnedRig(assets.hero).distance(assets.deathPose(death), to: assets.deathPositions(death).map { $0 / 256 })
            < tolerance)

    // Fixed-point rigs: the game cuts every coordinate down to 1/256 m, so each is within half of that.
    let rounding = Float(3).squareRoot() * 0.5 / 256 + tolerance
    let bird = assets.airScreamer
    for frame in stride(from: 0, to: bird.frameCount - 1, by: 11) {
        let pose = AirPose(
            model: bird, sample: PoseSample(frame: frame, next: frame + 1, fraction: 0.4),
            position: [-40000, -9000, 21000], yaw: 700, pitch: 90, roll: -60, bend: 120, scale: .large)
        #expect(
            try SkinnedRig(bird).distance(pose.characterPose, to: pose.positions(model: bird)) < rounding, "\(frame)")
    }
    for model in [assets.scratcher.model, assets.creeper.model, assets.romper.model] {
        let rig = SkinnedRig(model)
        for frame in stride(from: 0, to: model.frameCount - 1, by: 11) {
            let pose = EnemyPose(
                model: model, sample: PoseSample(frame: frame, next: frame + 1, fraction: 0.4),
                position: [-40000, -9000, 21000], yaw: 700, roll: 50)
            #expect(
                try rig.distance(pose.characterPose, to: pose.positions(model: model)) < rounding,
                "\(model.name) \(frame)")
        }
    }
}

/// Every rig turns its authored normals with their joints, whichever way the game builds those.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
@MainActor func skinnedNormalsFollowTheirJoints() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let tolerance: Float = 1e-3
    let sample = PoseSample(frame: 34)

    for model in [assets.hero, assets.dog] {
        #expect(try SkinnedRig(model).normalError(model.pose(sample: sample)) < tolerance, "\(model.name)")
    }
    for model in [assets.scratcher.model, assets.creeper.model] {
        let pose = EnemyPose(model: model, sample: sample, position: [-40000, -9000, 21000], yaw: 700, roll: 50)
        #expect(try SkinnedRig(model).normalError(pose.characterPose) < tolerance, "\(model.name)")
    }
    let bird = AirPose(
        model: assets.airScreamer, sample: sample, position: [-40000, -9000, 21000],
        yaw: 700, pitch: 90, roll: -60, bend: 120, scale: .large)
    #expect(try SkinnedRig(assets.airScreamer).normalError(bird.characterPose) < tolerance)
}

/// A model on a `CharacterMesh`, read back corner by corner.
@MainActor private struct SkinnedRig {
    private let model: CharacterModel
    private let root = Node(name: "Root")
    private let mesh: CharacterMesh

    init(_ model: CharacterModel) {
        self.model = model
        mesh = CharacterMesh(parent: root)
        mesh.install(model.skin, material: BasicMaterial(color: Vector3(1, 1, 1)))
    }

    /// The largest distance between a shown corner and its place in `expected`, the model's corners in metres.
    func distance(_ pose: CharacterPose, to expected: [SIMD3<Float>]) throws -> Float {
        mesh.pose(pose.joints, variants: pose.variants)
        let hands = model.hands.sorted { $0.key < $1.key }.map(\.value)
        let body = expected.indices.filter { index in !hands.contains { $0.contains(index) } }
        let parts = try #require(root.children.first).children
        try #require(parts.count == 1 + hands.count)

        var largest: Float = 0
        for (part, corners) in zip(parts, [body] + hands.map(Array.init)) {
            // The game collapses the hands it hides.
            #expect(part.isVisible == (corners.contains { expected[$0] != .zero }))
            guard part.isVisible else { continue }
            let shown = try #require(part.getComponent(MeshComponent.self)).mesh.deformedVertices
            try #require(shown.count == corners.count)
            for (vertex, corner) in zip(shown, corners) {
                let p = vertex.position
                largest = max(largest, simd_distance(SIMD3(p.x, p.y, p.z), expected[corner]))
            }
        }
        return largest
    }

    /// The largest distance between a shown corner's normal and its authored one turned by its joint.
    func normalError(_ pose: CharacterPose) throws -> Float {
        mesh.pose(pose.joints, variants: pose.variants)
        let parts = try #require(root.children.first).children
        let authored = model.skin.parts
        try #require(parts.count == authored.count)

        var largest: Float = 0
        for (part, source) in zip(parts, authored) where part.isVisible {
            let shown = try #require(part.getComponent(MeshComponent.self)).mesh.deformedVertices
            try #require(shown.count == source.corners.count)
            for (vertex, corner) in zip(shown, source.corners) {
                let turned = pose.joints[corner.joint] * SIMD4(corner.normal, 0)
                let expected = simd_normalize(SIMD3(turned.x, turned.y, turned.z))
                let normal = SIMD3(vertex.normal.x, vertex.normal.y, vertex.normal.z)
                largest = max(largest, simd_distance(normal, expected))
            }
        }
        return largest
    }
}
