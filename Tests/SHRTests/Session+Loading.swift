@testable import SHR

extension Session {
    /// Goes on until everything has loaded. The window would draw the loading screen and the game behind it.
    func finishLoading() async throws {
        while loading {
            loadingScreen?.tick(seconds: 0.05)
            loadingScreen?.countFrame()
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
