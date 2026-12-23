// Release builds of the package compile this target too, but without access to internal symbols.
#if DEBUG
    import Foundation
    import SHCore
    @testable import SH1Assets

    // The vertices that the game's own bones give, computed one by one. The renderer only gets the joints and lets the
    // GPU move the mesh, so tests compare against these. In the order of the model's corners.

    extension Armament {
        /// Harry with the weapon, in the disc's units. Both are empty for another rig.
        package func vertices(
            hero: CharacterModel, locomotion: PoseSample, from: PoseSample?, blend: Float,
            upper: PoseSample?, weight: Float, pitch: Float, yaw: Float = 0, running: Bool = false,
            mapBank: Data? = nil
        ) -> (hero: [SIMD3<Float>], item: [SIMD3<Float>]) {
            guard
                let pose = skeleton(
                    hero: hero, locomotion: locomotion, from: from, blend: blend, upper: upper,
                    weight: weight, pitch: pitch, yaw: yaw, mapBank: mapBank)
            else { return ([], []) }

            return (hero.vertices(pose: pose, weapon: weapon, running: running), model.vertices(pose: pose))
        }
    }

    extension CombatAssets {
        /// Harry in ``deathPose(_:from:blend:reaction:)``, in the disc's units.
        package func deathPositions(
            _ sample: PoseSample, from: PoseSample? = nil, blend: Float = 1, reaction: HarryReaction = .torso
        ) -> [SIMD3<Float>] {
            hero.vertices(pose: deathSkeleton(sample, from: from, blend: blend, reaction: reaction))
        }
    }

    extension EnemyPose {
        /// In metres, each coordinate cut down to 1/256 m.
        package func positions(model: CharacterModel) -> [SIMD3<Float>] {
            model.positions(on: bones)
        }
    }

    extension AirPose {
        /// In metres, each coordinate cut down to 1/256 m.
        package func positions(model: CharacterModel) -> [SIMD3<Float>] {
            model.positions(on: bones)
        }
    }

    private extension CharacterModel {
        func positions(on bones: [CombatBone]) -> [SIMD3<Float>] {
            points.map { bones[$0.joint].world(SIMD3<Int>($0.local)) }
        }
    }
#endif
