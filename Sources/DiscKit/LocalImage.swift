import Foundation

extension Library {
    /// Prefer the last selection. A raw image and its ECM copy are one disc.
    package static func localImage(in files: [URL], last: URL?) -> URL? {
        let images = files.filter { ["bin", "ecm"].contains($0.pathExtension.lowercased()) }
        if let match = images.first(where: { $0.lastPathComponent == last?.lastPathComponent }) {
            return match
        }
        let groups = Dictionary(grouping: images) { url in
            let raw = url.pathExtension.lowercased() == "ecm" ? url.deletingPathExtension() : url
            return raw.lastPathComponent
        }
        guard groups.count == 1, let pair = groups.values.first else { return nil }
        return pair.first { $0.pathExtension.lowercased() == "bin" } ?? pair.first
    }
}
