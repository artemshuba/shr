import Metal
import Testing

extension Trait where Self == ConditionTrait {
    /// Skips a test that renders on machines without an Apple GPU.
    package static var needsMetal: Self {
        .enabled(if: MTLCreateSystemDefaultDevice()?.supportsFamily(.apple1) == true, "No Apple GPU")
    }
}
