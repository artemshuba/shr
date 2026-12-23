import Foundation
import simd

/// Dead leaves and twigs, drawn here for the port. The disc has leaves only as whole crowns.
enum LitterLeaf: Int, CaseIterable {
    case maple, beech, curled, twig

    /// Half the thickness of a leaf's stalk and of a twig.
    private static let stalk: Float = 0.028, wood: Float = 0.05
    /// The lobes of a maple leaf: the direction from the upright in radians and the length.
    private static let lobes: [(angle: Float, length: Float)] = [
        (0, 1.25), (0.82, 1.08), (-0.82, 1.08), (1.75, 0.72), (-1.75, 0.72),
    ]
    /// The lines of a twig.
    private static let branches: [(from: SIMD2<Float>, to: SIMD2<Float>)] = [
        ([-0.75, -0.85], [0.05, 0.05]), ([0.05, 0.05], [0.45, 0.95]), ([-0.2, -0.24], [-0.5, 0.45]),
        ([0.2, 0.38], [0.85, 0.5]),
    ]

    /// The brightness at a point, or `nil` beside the leaf. Both coordinates run from -1 to 1, and the tip is up.
    func shade(at p: SIMD2<Float>) -> Float? {
        switch self {
        case .maple: Self.maple(p)
        case .beech: Self.blade(p, halfWidth: 0.5)
        case .curled: Self.curled(p)
        case .twig: Self.twig(p)
        }
    }

    private static func maple(_ p: SIMD2<Float>) -> Float? {
        let q = p - [0, -0.32]
        var inside = 0.24 - simd_length(q - [0, 0.12]), vein = false
        for lobe in lobes {
            let along = SIMD2(sin(lobe.angle), cos(lobe.angle))
            let t = simd_dot(q, along) / lobe.length, side = abs(q.x * along.y - q.y * along.x) / lobe.length
            guard t > 0, t < 1 else { continue }

            // Widest near the middle, with a few coarse teeth toward the tip.
            let profile = t < 0.45 ? 0.5 + t * 1.1 : (1 - t) * 1.81
            let tooth = abs(fraction(t * 3.4) - 0.5) * 0.16 * simd_smoothstep(0.2, 0.5, t)
            inside = max(inside, 0.27 * profile + tooth * (1 - t) - side)
            vein = vein || side < 0.014 || (t > 0.2 && side < 0.2 && fraction((t - side) * 5) < 0.1)
        }
        guard inside > 0 else { return stem(p, top: -0.3) }
        return surface(inside, vein: vein)
    }

    private static func blade(_ p: SIMD2<Float>, halfWidth: Float) -> Float? {
        let t = (p.y + 0.62) / 1.58
        guard t > 0, t < 1 else { return stem(p, top: -0.6) }

        let side = abs(p.x), tooth = fraction(t * 13) * 0.035
        let inside = halfWidth * sin(.pi * pow(t, 0.8)) + tooth - side
        guard inside > 0 else { return nil }
        return surface(inside, vein: side < 0.02 || fraction((t - side * 0.55) * 8) < 0.13)
    }

    /// A narrow blade that dried into an arc. One half stands up and shades the other.
    private static func curled(_ p: SIMD2<Float>) -> Float? {
        let bent = SIMD2(p.x - 0.5 * p.y * p.y + 0.25, p.y)
        return blade(bent, halfWidth: 0.36).map { $0 * (bent.x > 0 ? 0.62 : 1.12) }
    }

    private static func twig(_ p: SIMD2<Float>) -> Float? {
        for (index, branch) in branches.enumerated() {
            let line = branch.to - branch.from, t = simd_dot(p - branch.from, line) / simd_length_squared(line)
            guard t > 0, t < 1 else { continue }

            let thickness = wood * (index == 0 ? 1.25 : 1 - 0.5 * t)
            let offset = simd_dot(p - branch.from, simd_normalize(SIMD2(-line.y, line.x)))
            if abs(offset) < thickness { return 0.9 + 0.35 * offset / thickness }
        }
        return nil
    }

    private static func stem(_ p: SIMD2<Float>, top: Float) -> Float? {
        p.y > -0.98 && p.y < top && abs(p.x - 0.12 * (p.y - top) * (p.y - top)) < stalk ? 0.8 : nil
    }

    /// Leaves dry from the edge, and their veins stay pale.
    private static func surface(_ inside: Float, vein: Bool) -> Float {
        (0.62 + 0.38 * simd_smoothstep(0, 0.1, inside)) * (vein ? 1.3 : 1)
    }

    private static func fraction(_ value: Float) -> Float { value - floor(value) }
}
