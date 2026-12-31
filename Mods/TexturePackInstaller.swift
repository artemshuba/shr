import Foundation

/// Puts a texture pack that the player has chosen where the game looks for it.
package struct TexturePackInstaller: Sendable {
    package enum Failure: LocalizedError {
        case damagedArchive, noPack, unsupported

        package var errorDescription: String? {
            switch self {
            case .damagedArchive:
                "The file cannot be unpacked. It is not a zip, or it is damaged. Try to download it again."
            case .noPack: "There is no HD Textures pack in it. Choose the zip or the folder “HD Textures”."
            case .unsupported: "This HD Textures pack is for another version of SHR."
            }
        }
    }

    /// Leaves out what would land outside of its folder, and reports it as a failure.
    private static let unpacker = URL(filePath: "/usr/bin/tar")
    private static let folderName = "HD Textures"

    /// The folder for packs, such as ``TexturePack/userFolder``.
    private let library: URL
    private var files: FileManager { .default }

    package init(library: URL) { self.library = library }

    /// Takes the place of every older pack. After an error, the older pack is still there.
    ///
    /// - Parameter choice: A zip, the folder of a pack or a folder around it. It stays as it is.
    package func install(_ choice: URL) throws -> TexturePack {
        try files.createDirectory(at: library, withIntermediateDirectories: true)
        // On the disk of the library, so that nothing has to be copied in the last step.
        let workshop = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: library, create: true)
        defer { try? files.removeItem(at: workshop) }

        let fresh = try prepare(choice.resolvingSymlinksInPath(), in: workshop)
        try replacePacks(with: fresh, workshop: workshop)
        guard let pack = TexturePack.find(in: library).pack else { throw Failure.noPack }

        return pack
    }

    /// - Returns: The folder of a pack that the game can read, in the workshop.
    private func prepare(_ choice: URL, in workshop: URL) throws -> URL {
        guard try choice.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            let unpacked = workshop.appending(path: "Unpacked", directoryHint: .isDirectory)
            try files.createDirectory(at: unpacked, withIntermediateDirectories: false)
            try unpack(choice, into: unpacked)
            return try pack(in: unpacked).folder
        }

        let copy = workshop.appending(path: "Copy", directoryHint: .isDirectory)
        try files.copyItem(at: pack(in: choice).folder.resolvingSymlinksInPath(), to: copy)
        return copy
    }

    private func unpack(_ archive: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = Self.unpacker
        process.arguments = ["-xf", archive.path, "-C", folder.path]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.damagedArchive }
    }

    /// The folder itself can be the pack, or one of those in it.
    private func pack(in folder: URL) throws -> TexturePack {
        switch TexturePack.status(of: folder) ?? TexturePack.find(in: folder) {
        case .missing: throw Failure.noPack
        case .unsupported: throw Failure.unsupported
        case .installed(let pack):
            guard !pack.pictures.isEmpty else { throw Failure.noPack }

            return pack
        }
    }

    private func replacePacks(with fresh: URL, workshop: URL) throws {
        var moved = [(from: URL, to: URL)]()
        do {
            for old in TexturePack.folders(in: library) {
                let place = workshop.appending(path: "Old \(moved.count)")
                try files.moveItem(at: old, to: place)
                moved.append((old, place))
            }
            try files.moveItem(at: fresh, to: freePlace())
        } catch {
            for (from, to) in moved.reversed() { try? files.moveItem(at: to, to: from) }
            throw error
        }
    }

    /// Something that is no pack can have the usual name. It is not for the game to remove.
    private func freePlace() -> URL {
        var place = library.appending(path: Self.folderName), number = 1
        while files.fileExists(atPath: place.path) {
            number += 1
            place = library.appending(path: "\(Self.folderName) \(number)")
        }
        return place
    }
}
