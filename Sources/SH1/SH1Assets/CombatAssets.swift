import Foundation
import SHCore
import simd

package enum Weapon: Int, CaseIterable, Sendable {
    case handgun, shotgun, pipe
}

struct WeaponLayer {
    let bank: Data
    let sample: PoseSample
    let weight, pitch: Float
}

/// The same skeleton drives HERO and the PLM attached to HarryBone_RightHand.
package struct Armament: Sendable {
    package let model: CharacterModel
    let bank: Data
    package let attack: Data
    package let reload: Data?
    package let impact: Data
    let weapon: Weapon

    private func layer(_ upper: PoseSample?, weight: Float, pitch: Float) -> WeaponLayer? {
        let keys = 568..<(568 + bank.count / 156)
        guard let upper, keys.contains(upper.frame), keys.contains(upper.next) else { return nil }
        return WeaponLayer(bank: bank, sample: upper, weight: weight, pitch: pitch)
    }

    private var tip: SIMD3<Float> {
        switch weapon {
        case .handgun: [2, -15, 71]
        case .shotgun: [3, -18, 109]
        case .pipe: [15, -112, 180]
        }
    }

    package func anchors(hero: CharacterModel, locomotion: PoseSample, from: PoseSample?, blend: Float,
                         upper: PoseSample?, pitch: Float) -> (hand: SIMD3<Float>, tip: SIMD3<Float>) {
        let pose = hero.skeleton(sample: locomotion, from: from, blend: blend, stabilizeIdle: true,
                                 upper: layer(upper, weight: 1, pitch: pitch))
        let scale = SIMD3<Float>(1,-1,-1) / 256
        return (pose[10].offset * scale, pose[10].point(tip) * scale)
    }

    package func vertices(hero: CharacterModel, locomotion: PoseSample, from: PoseSample?, blend: Float,
                          upper: PoseSample?, weight: Float, pitch: Float, running: Bool = false) -> (hero: [SIMD3<Float>], item: [SIMD3<Float>]) {
        guard hero.name == "HERO", hero.jointCount == 18, hero.frameCount == 568 else { return ([], []) }
        let layer = layer(upper, weight: weight, pitch: pitch)
        let pose = hero.skeleton(sample: locomotion, from: from, blend: blend, stabilizeIdle: true, upper: layer)
        return (hero.vertices(pose: pose, weapon: weapon, running: running), model.vertices(pose: pose))
    }
}

package struct CombatAssets: Sendable {
    package let dog: CharacterModel
    package let hero: CharacterModel
    package let dogCollision: GroanerCollision
    package let effects: Atlas
    private let weapons: [Armament]
    package subscript(_ weapon: Weapon) -> Armament { weapons[weapon.rawValue] }

    package init(_ library: Library) throws {
        dog = try library.model("DOG")
        hero = try CharacterModel(name: "HERO", geometry: library.file("CHARA/HERO.ILM"),
                                  texture: library.file("CHARA/HERO.TIM"), motion: library.file("ANIM/HB_BASE.ANM"),
                                  texturePath: "CHARA/HERO.TIM", motionPath: "ANIM/HB_BASE.ANM", combatHands: true)
        dogCollision = try GroanerCollision(library.file("VIN/MAP2_S00.BIN"))
        effects = try Atlas(library.file("TIM/BLD.TIM"))
        guard effects.width == 256, effects.height == 256, effects.palettes == 16 else {
            throw FormatError("Unexpected BLD effects atlas.")
        }
        let base = try library.file("ANIM/HB_BASE.ANM")
        let motion = try Motion(base)
        guard motion.frames == 568, motion.stride == 156, motion.joints.count == 18, dog.frameCount >= 397 else {
            throw FormatError("Unexpected PAL combat rig.")
        }
        weapons = try Weapon.allCases.map { weapon in
            let name, suffix, sound: String
            let last: Int
            switch weapon {
            case .handgun: (name, suffix, sound, last) = ("HANDGUN", "4", "PISTOL", 658)
            case .shotgun: (name, suffix, sound, last) = ("SHOTGUN", "52", "SHOTGUN", 641)
            case .pipe: (name, suffix, sound, last) = ("PIPE", "2", "FUEL", 659)
            }
            let texture = weapon == .pipe ? "ITEM/PIPE.TIM" : "CHARA/HERO.TIM"
            let path = "ANIM/HB_WEP\(suffix).ANM"
            let keys = try library.file(path)
            try keys.check(0, (last - 568 + 1) * motion.stride)
            let item = try CharacterModel(name: name, geometry: library.file("ITEM/\(name).PLM"),
                                          texture: library.file(texture), motion: base,
                                          texturePath: texture, motionPath: path, attachment: 10)
            let vab = try library.file("SND/\(sound).VAB")
            let attackTone = weapon == .pipe ? 1 : 0
            return try Armament(model: item, bank: keys,
                                attack: MapSound(bank: vab, toneIndex: attackTone, note: 48 + attackTone).wave,
                                reload: weapon == .pipe ? nil : MapSound(bank: vab, toneIndex: 1, note: 49).wave,
                                impact: MapSound(bank: vab, toneIndex: 3, note: 51).wave,
                                weapon: weapon)
        }
    }
}
