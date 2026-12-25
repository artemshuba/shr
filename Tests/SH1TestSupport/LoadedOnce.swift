import Synchronization

/// A value that the first test to ask for it loads and all later ones share.
///
/// Tests run in parallel. The others wait for the first instead of loading the same data next to it.
final class LoadedOnce<Value: Sendable>: Sendable {
    private let load: @Sendable () throws -> Value
    private let result = Mutex<Result<Value, any Error>?>(nil)

    init(_ load: @escaping @Sendable () throws -> Value) {
        self.load = load
    }

    func value() throws -> Value {
        try result.withLock { result in
            let loaded = result ?? Result { try load() }
            result = loaded
            return loaded
        }.get()
    }

    /// Lets go of the value. The next test to ask for it loads it again.
    func release() {
        result.withLock { $0 = nil }
    }
}
