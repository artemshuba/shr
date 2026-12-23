import Foundation

/// A pair of s_CharaKeyframe records. The hit test uses height and the
/// box offset. Actor movement uses bottomExtent and the cylinder offset.
package struct EnemyShape: Sendable {
    package let top, bottom, aim, radius: Float
    package let floor, outerRadius: Float
    package let offset, cylinder: SIMD2<Float>

    /// Metres and positive heights from native Q12 values, for a volume that code computes.
    package init(
        top: Int, floor: Int, bottom: Int, aim: Int, outerRadius: Int, radius: Int, offset: SIMD2<Int>,
        cylinder: SIMD2<Int>
    ) {
        func metres(_ value: Int) -> Float { Float(value) / 4096 }
        self.top = metres(top)
        self.floor = metres(floor)
        self.bottom = metres(bottom)
        self.aim = metres(aim)
        self.outerRadius = metres(outerRadius)
        self.radius = metres(radius)
        self.offset = [metres(offset.x), metres(offset.y)]
        self.cylinder = [metres(cylinder.x), metres(cylinder.y)]
    }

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
