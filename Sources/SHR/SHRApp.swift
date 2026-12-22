import SwiftUI
import DiscKit

@main
struct SHRApp: App {
    @State private var session = Session()
    var body: some SwiftUI.Scene {
        Window("SHR  ·  Atomic", id: "shr") {
            RootView(session: session)
                .frame(minWidth: 850, minHeight: 580)
                .preferredColorScheme(.dark)
                .onAppear {
                    guard let disc = startupDisc() else { return }
                    let args = CommandLine.arguments
                    let initial: Location? = args.contains("--town") ? .town : (args.contains("--cafe") ? .cafe : nil)
                    session.open(disc, initial: initial)
                }
        }
        .defaultSize(width: 1060, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Disc Image…") { session.choose() }.keyboardShortcut("o")
                Button("Save Frame…") { session.export() }.keyboardShortcut("s")
                    .disabled(session.content == nil || session.loading)
            }
        }
    }

    private func startupDisc() -> URL? {
        let files = FileManager.default
        if let arg = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("/") }) {
            return files.fileExists(atPath: arg) ? URL(fileURLWithPath: arg) : nil
        }

        // Resolve a project-local image before probing a saved path in a
        // protected folder. Even a file existence check can prompt on macOS.
        let bundle = Bundle.main.bundleURL
        let root = bundle.pathExtension == "app" ? bundle.deletingLastPathComponent() : URL.currentDirectory()
        let folder = root.appendingPathComponent("LocalDiscs", isDirectory: true)
        let last = UserDefaults.standard.string(forKey: "lastDisc").map { URL(fileURLWithPath: $0) }
        let images = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                     options: .skipsHiddenFiles)) ?? []
        if let local = Library.localImage(in: images, last: last) { return local }
        guard let last, files.fileExists(atPath: last.path) else { return nil }
        return last
    }
}
