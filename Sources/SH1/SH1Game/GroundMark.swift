import SH1Assets

/// Something that the larva leaves on the floor for a while: a scratch, a hole or the dirt around it.
package struct GroundMark: Equatable, Sendable {
    /// How a kind of mark comes and goes. Q12, seconds and parts a second.
    struct Course: Equatable, Sendable {
        /// func_800D1FF4
        static let scratch = Course(
            life: 12288, fading: 4915, size: 4096, growth: 0, strength: 4096, rise: 0, fall: 1228)
        /// func_800D2ED0
        static let hole = Course(
            life: 32768, fading: 11059, size: 0, growth: 2048, strength: 4096, rise: 0, fall: 1638)
        /// func_800D2D28
        static let dirt = Course(
            life: 18432, fading: 11059, size: 1638, growth: 2867, strength: 2048, rise: 2048, fall: 1638)

        /// How long it lasts, and what is left when it begins to fade.
        let life, fading: Int
        /// The size at first and what it gains until it is whole.
        let size, growth: Int
        /// The same for the strength, and what that loses in the end.
        let strength, rise, fall: Int
    }

    private static let full = 4096

    private let course: Course
    private var life = 0
    /// Q12
    package private(set) var size = 0, strength = 0
    /// Native Q8.
    private var position = SIMD3<Int>.zero
    /// Whether the last update draws it.
    package private(set) var isVisible = false

    var isFree: Bool { life <= 0 }
    /// Metres in world space.
    package var point: SIMD3<Float> { (position &<< 4).rendered }

    init(_ course: Course) { self.course = course }

    /// - Parameter place: Native Q12.
    mutating func start(at place: SIMD3<Int>) {
        life = course.life
        size = course.size
        strength = course.strength
        position = place &>> 4
    }

    mutating func advance(_ delta: Int) {
        isVisible = !isFree
        guard isVisible else { return }

        size = min(size + (delta * course.growth) >> 12, Self.full)
        if life > course.fading {
            strength = min(strength + (delta * course.rise) >> 12, Self.full)
        } else {
            strength = max(strength - (delta * course.fall) >> 12, 0)
        }
        life -= delta
    }
}
