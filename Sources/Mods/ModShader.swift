import Foundation

/// The Metal sources that the mods bring along. Atomic compiles them at run time.
enum ModShader {
    static func source(_ name: String) throws -> String {
        guard let file = Bundle.module.url(forResource: name, withExtension: "metal") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: file, encoding: .utf8)
    }
}
