import Foundation

/// A pair of s_CharaKeyframe records. The hit test uses height and the
/// box offset. Actor movement uses bottomExtent and the cylinder offset.
package struct EnemyShape: Sendable {
    package let top, bottom, aim, radius: Float
    package let floor, outerRadius: Float
    package let offset, cylinder: SIMD2<Float>

    init(_ data: Data, first: Int, second: Int, fraction: Int, outer: Int? = nil) {
        let a = first * 20, b = second * 20
        func q(_ field: Int) -> Float {
            let sum = data.i16(a + field) * (4096 - fraction) + data.i16(b + field) * fraction
            return Float(sum >> 12) / 4096
        }
        top = -q(0)
        floor = -q(2)
        bottom = -q(4)
        aim = -q(6)
        outerRadius = outer.map { Float($0) / 4096 } ?? q(8)
        radius = q(10)
        offset = [q(12), q(14)]
        cylinder = [q(16), q(18)]
    }
}
