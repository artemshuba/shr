import Foundation

/// Settings for one test. A real suite would leave a file in the user's Library.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }

    override func string(forKey key: String) -> String? { values[key] as? String }

    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}
