import SHCore
import SH1TestSupport
import Testing
import simd
@testable import SH1Assets

/// Chara_ModelBoneScaleSet, the tilt of a body, and the two poses that Cybil can have at once.
@Suite(.needsDisc)
struct CharacterShapeTests {
    private static let chest = 1, head = 2, thigh = 12

    @Test func bonesGrowWithThoseBelowThem() throws {
        let model = try TestDisc.combatAssets().monsterCybil.model
        let pose = model.pose(sample: PoseSample(frame: 0))
        #expect(model.scaled(pose, by: [Self.chest: .one]).joints == pose.joints)

        let large = model.scaled(pose, by: [Self.chest: SIMD3(repeating: 2)])
        // The bone itself stays where it is. What hangs from it is twice as far away, and as large.
        #expect(Self.distance(large, pose, Self.chest) < 0.001)
        let last = simd_distance(Self.place(pose, Self.head), Self.place(pose, Self.chest))
        let now = simd_distance(Self.place(large, Self.head), Self.place(large, Self.chest))
        #expect(last > 0 && abs(now - 2 * last) < 0.001)
        #expect(large.joints[Self.thigh] == pose.joints[Self.thigh])
    }

    /// The root of the original lies on the floor, so a small body is as near to it as a large one in proportion.
    @Test func wholeBodyGrowsFromTheFloor() throws {
        let model = try TestDisc.combatAssets().twinfeeler.model, scale: Float = 0.25
        let pose = model.pose(sample: PoseSample(frame: 0)), floor = SIMD3<Float>(0, -model.rootHeight, 0)
        let small = model.scaled(pose, by: [0: SIMD3(repeating: scale)])
        #expect(pose.joints.indices.contains { simd_distance(Self.place(pose, $0), floor) > 0.3 })
        for bone in pose.joints.indices {
            let before = Self.place(pose, bone) - floor, after = Self.place(small, bone) - floor
            #expect(simd_distance(after, before * scale) < 0.001)
        }
    }

    /// A body that lies down turns around the floor below it.
    @Test func bodyTiltsAroundTheFloor() throws {
        let model = try TestDisc.combatAssets().monsterCybil.model
        // The bones are around the root, which stands this high above the floor.
        let pose = model.pose(sample: PoseSample(frame: 0)), floor = SIMD3<Float>(0, -model.rootHeight, 0)
        #expect(model.tilted(pose, pitch: 0, roll: 0).joints == pose.joints)

        let lying = model.tilted(pose, pitch: 1024, roll: 0)
        for bone in pose.joints.indices {
            let before = Self.place(pose, bone) - floor, after = Self.place(lying, bone) - floor
            #expect(abs(simd_length(before) - simd_length(after)) < 0.001)
            #expect(abs(after.z - before.y) < 0.001 && abs(after.y + before.z) < 0.001)
        }
    }

    /// Anim_BonesUpdate with HARRY_UPPER_BODY_BONE_MASK: the legs keep their own keys.
    @Test func upperHalfHasItsOwnKeys() throws {
        let model = try TestDisc.combatAssets().monsterCybil.model, motion = model.motion
        let legs = PoseSample(frame: 0), arms = PoseSample(frame: model.frameCount / 2)
        let mixed = motion.pose(legs, torso: arms), whole = motion.pose(legs)
        #expect(mixed[Self.thigh].basis == whole[Self.thigh].basis)
        #expect(mixed[Self.head].basis != whole[Self.head].basis)
        #expect(motion.pose(legs, torso: legs).map(\.basis) == whole.map(\.basis))
    }

    private static func place(_ pose: CharacterPose, _ bone: Int) -> SIMD3<Float> {
        let column = pose.joints[bone].columns.3
        return [column.x, column.y, column.z]
    }

    private static func distance(_ first: CharacterPose, _ second: CharacterPose, _ bone: Int) -> Float {
        simd_distance(place(first, bone), place(second, bone))
    }
}
