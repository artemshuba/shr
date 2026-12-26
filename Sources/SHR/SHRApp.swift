import AppKit
import SwiftUI
import SH1Assets
import SH1Game
import SHRendering
import SH1Rendering

@main
struct SHRApp: App {
    private static let isBundled = Bundle.main.bundleURL.pathExtension == "app"
    private static let start = StartArguments(CommandLine.arguments)

    @State private var session = Session(isDeveloper: start.isDeveloper)

    init() {
        // The SwiftPM executable runs without an app bundle.
        if !Self.isBundled {
            NSApplication.shared.setActivationPolicy(.regular)
        }
    }

    var body: some SwiftUI.Scene {
        Window("SHR", id: "shr") {
            RootView(session: session)
                .frame(minWidth: 640, minHeight: 360)
                .preferredColorScheme(.dark)
                .onAppear {
                    // WindowServer rejects activation before the first window exists.
                    if !Self.isBundled {
                        DispatchQueue.main.async {
                            NSApp.windows.first(where: { $0.canBecomeMain })?.orderFrontRegardless()
                            NSApp.activate()
                        }
                    }
                    guard session.game == nil, session.title == nil, !session.loading, let disc = startupDisc()
                    else { return }

                    let start = Self.start
                    session.open(
                        disc, initial: start.location, combat: start.isCombat,
                        rules: start.opponents.map { CombatRules(opponents: $0) })
                }
        }
        .defaultSize(width: 1280, height: 720)
        .commands {
            // Everything is in the options of the game.
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .undoRedo) {}
            CommandGroup(replacing: .pasteboard) {}
            CommandGroup(replacing: .help) {}
        }
    }

    static var projectRoots: [URL] {
        // The disc and optional local textures share the same search roots.
        var roots: [URL]
        if isBundled {
            roots = [Bundle.main.bundleURL.deletingLastPathComponent()]
        } else {
            // Xcode's working directory is in DerivedData, outside the package.
            let packageRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            roots = [URL.currentDirectory(), packageRoot]
        }
        // The shared Xcode scheme runs the app from DerivedData.
        if let root = ProcessInfo.processInfo.environment["SHR_PROJECT_ROOT"], root.hasPrefix("/") {
            roots.insert(URL(fileURLWithPath: root, isDirectory: true), at: 0)
        }
        return roots
    }

    private func startupDisc() -> URL? {
        let files = FileManager.default
        if let arg = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("/") }) {
            return files.fileExists(atPath: arg) ? URL(fileURLWithPath: arg) : nil
        }

        // Prefer a local image before probing a saved path in a protected folder.
        // Even a file existence check can prompt on macOS.
        let last = UserDefaults.standard.string(forKey: "lastDisc").map { URL(fileURLWithPath: $0) }
        for root in Self.projectRoots {
            let folder = root.appendingPathComponent("LocalDiscs", isDirectory: true)
            let images =
                (try? files.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil,
                    options: .skipsHiddenFiles)) ?? []
            if let local = Library.localImage(in: images, last: last) { return local }
        }
        guard let last, files.fileExists(atPath: last.path) else { return nil }
        return last
    }
}
