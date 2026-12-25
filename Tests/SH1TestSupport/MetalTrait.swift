import Metal
import Testing

/// Marks a test that renders or creates a stage.
///
/// It skips the test on machines without an Apple GPU and lets only a few such tests run at once. A test waits for its
/// pictures, and Swift Testing starts others in the meantime. Without a limit almost all of them hold a stage together,
/// which takes about 250 megabytes each.
package struct MetalTrait: TestTrait, TestScoping {
    private static let hasAppleGPU = ConditionTrait.enabled(
        if: MTLCreateSystemDefaultDevice()?.supportsFamily(.apple1) == true, "No Apple GPU")

    package func prepare(for test: Test) async throws {
        try await Self.hasAppleGPU.prepare(for: test)
    }

    package func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        await RenderSlots.shared.enter()
        defer { await RenderSlots.shared.leave() }

        try await function()
    }
}

extension Trait where Self == MetalTrait {
    /// See ``MetalTrait``.
    package static var needsMetal: Self { MetalTrait() }
}
