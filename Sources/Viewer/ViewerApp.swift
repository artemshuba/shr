import SwiftUI
import Carbon.HIToolbox
import DiscKit
import AtomicBase

@main
struct ViewerApp: App {
    @State private var session = Session()
    var body: some SwiftUI.Scene {
        Window("Silent Hill  ·  Atomic", id: "viewer") {
            Viewer(session: session)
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
                    .disabled(session.model == nil)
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
                                                    options: .skipsHiddenFiles))?.filter {
            ["bin", "ecm"].contains($0.pathExtension.lowercased())
        } ?? []
        if let match = images.first(where: { $0.lastPathComponent == last?.lastPathComponent }) { return match }
        if images.count == 1 { return images[0] }
        guard let last, files.fileExists(atPath: last.path) else { return nil }
        return last
    }
}

private struct Viewer: View {
    @Bindable var session: Session
    @Environment(\.scenePhase) private var scenePhase
    @State private var search = ""
    @State private var dragStart: SIMD2<Float>?
    @State private var pinchStart: Float?
    @FocusState private var navigating: Bool
    @State private var movementMonitor: Any?
    private let accent = Color(red: 0.73, green: 0.82, blue: 0.66)

    var body: some View {
        Group {
            if let library = session.library, let stage = session.stage, let model = session.model {
                HStack(spacing: 0) {
                    sidebar(library)
                    Divider()
                    VStack(spacing: 0) {
                        if let map = session.map { mapHeader(map) } else { header(model) }
                        Divider()
                        if session.showTexture {
                            AtlasView(atlas: model.atlas)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            if session.map != nil {
                                scene(stage)
                                    .overlay { MapLookSurface(session: session, focus: { navigating = true }) }
                                    .focusable()
                                    .focusEffectDisabled()
                                    .focused($navigating)
                                    .onAppear { navigating = true }
                                    .onChange(of: navigating, initial: true) { monitorMovement(navigating) }
                                    .onDisappear { monitorMovement(false) }
                                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                                        session.stopMoving()
                                    }
                                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                                        session.stopMoving()
                                    }
                            } else { modelViewport(stage) }
                        }
                        Divider()
                        if session.showTexture {
                            Text("\(model.texturePath)    /    \(model.atlas.width) × \(model.atlas.height)    /    4 bpp    /    \(model.atlas.palettes) palettes")
                                .font(.system(.body, design: .monospaced)).frame(height: 76)
                        } else if session.map != nil { mapControls } else { controls }
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Silent Hill", systemImage: "opticaldisc")
                } description: {
                    Text("Open a European PlayStation disc image (SLES-01514).\nSupports BIN and BIN.ECM files.")
                } actions: {
                    Button("Open Disc Image…") { session.choose() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .tint(accent)
        .overlay {
            if session.loading { ProgressView("Loading…").padding(24).background(.regularMaterial, in: .rect(cornerRadius: 16)) }
        }
        .disabled(session.loading)
        .alert("Viewer", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("OK") { session.error = nil }
        } message: { Text(session.error ?? "") }
    }

    // Track physical key pairs before SwiftUI dispatch. A release must still
    // clear the original key after a modifier or keyboard layout change.
    private func monitorMovement(_ enabled: Bool) {
        if let movementMonitor {
            NSEvent.removeMonitor(movementMonitor)
            self.movementMonitor = nil
        }
        session.stopMoving()
        guard enabled else { return }
        let bindings: [Int: Character] = [
            kVK_ANSI_W: "w", kVK_ANSI_A: "a", kVK_ANSI_S: "s",
            kVK_ANSI_D: "d", kVK_ANSI_Q: "q", kVK_ANSI_E: "e"
        ]
        movementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak session] event in
            guard let session else { return event }
            if event.type == .flagsChanged {
                session.running = event.modifierFlags.contains(.shift)
                return event
            }
            guard let key = bindings[Int(event.keyCode)] else { return event }
            if event.type == .keyUp {
                guard session.keys.contains(key) else { return event }
                session.key(key, down: false)
                return nil
            }
            guard event.window?.isKeyWindow == true, !(event.window?.firstResponder is NSTextView),
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  session.map != nil, !session.loading else { return event }
            session.running = event.modifierFlags.contains(.shift)
            if !event.isARepeat { session.key(key, down: true) }
            return nil
        }
    }

    private func sidebar(_ library: Library) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "opticaldisc").font(.title2).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Silent Hill").font(.headline)
                    Text("SLES-01514  /  PAL").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { session.choose() } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless).help("Open disc image")
            }.padding(.horizontal, 16).padding(.top, 16)
            Text("LOCATIONS").font(.caption.bold()).tracking(1.2)
                .foregroundStyle(.secondary).padding(.horizontal, 16)
            VStack(spacing: 3) {
                ForEach(Location.allCases, id: \.self) { place in
                    Button {
                        session.select(place)
                        navigating = true
                    } label: {
                        Label(place.rawValue, systemImage: place == .cafe ? "cup.and.saucer" : "building.2")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                            .background(session.map?.location == place ? accent.opacity(0.22) : .clear,
                                        in: .rect(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 10)
            Divider()
            TextField("Filter models", text: $search).textFieldStyle(.roundedBorder).padding(.horizontal, 12)
            Text("MODELS    \(library.names.count)").font(.caption.bold()).tracking(1.2)
                .foregroundStyle(.secondary).padding(.horizontal, 16)
            List(selection: Binding<String?>(get: { session.map == nil ? session.model?.name : nil }, set: { if let name = $0 { session.select(name) } })) {
                ForEach(library.names.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { name in
                    Label(name, systemImage: "cube").font(.system(.body, design: .monospaced)).tag(name)
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
        }.frame(width: 208)
    }

    private func header(_ model: CharacterModel) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name + ".ILM").font(.system(.title3, design: .monospaced, weight: .semibold))
                Text("\(model.triangles) triangles   ·   \(model.jointCount) joints   ·   \(model.frameCount) frames")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("View", selection: $session.showTexture) {
                Text("Model").tag(false)
                Text("Texture").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 160)
                .onChange(of: session.showTexture) { session.playing = false }
            Button { session.export() } label: { Image(systemName: "camera") }
                .help("Save model frame").disabled(session.showTexture)
        }.padding(.horizontal, 20).frame(height: 70)
    }

    private func mapHeader(_ map: MapScene) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(map.location.rawValue).font(.title3.bold())
                Text("\(map.chunks) sectors   ·   \(map.instances) objects   ·   \(map.triangles) triangles")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if map.location == .town {
                Picker("Mode", selection: Binding(get: { session.controlling }, set: {
                    session.controlHarry($0)
                    navigating = true
                })) {
                    Text("Harry").tag(true)
                    Text("Free camera").tag(false)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 174)
            }
            Toggle("Fog", isOn: $session.fog).toggleStyle(.switch).controlSize(.small)
                .onChange(of: session.fog) { if session.map != nil { session.orbit() } }
            Button { session.export() } label: { Image(systemName: "camera") }.help("Save location view")
        }.padding(.horizontal, 20).frame(height: 70)
    }

    private var mapControls: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                if session.controlling {
                    Text("W / S  Walk    ·    A / D  Turn    ·    Shift  Run").font(.callout)
                    Text("Q / E  Sidestep    ·    Q + E  Quick turn    ·    Drag to look")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Drag to look    ·    WASD to move    ·    Q / E down and up").font(.callout)
                    let p = session.position
                    Text(String(format: "X %.1f   Y %.1f   Z %.1f m", p.x, p.y, -p.z))
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Slider(value: $session.fov, in: 35...90) { Text("FOV") }
                .frame(width: 138).onChange(of: session.fov) { if session.map != nil { session.orbit() } }
            Button("Reset") { session.reset(); navigating = true }
        }.padding(.horizontal, 20).frame(height: 76)
    }

    private func scene(_ stage: Stage) -> some View {
        let active = (session.controlling && scenePhase == .active) || session.playing || !session.keys.isEmpty
        return SceneView(runtime: stage.runtime, renderingMode: active ? .continuous : .onDemand)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { stage.runtime.requestRender() }
    }

    private func modelViewport(_ stage: Stage) -> some View {
        scene(stage)
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { gesture in
                let base = dragStart ?? SIMD2(session.yaw, session.pitch)
                dragStart = base
                let sensitivity: Float = 0.012
                session.yaw = base.x - Float(gesture.translation.width)*sensitivity
                session.pitch = min(1.5, max(-1.5, base.y + Float(gesture.translation.height)*sensitivity))
                session.orbit()
            }.onEnded { _ in dragStart = nil })
            .simultaneousGesture(MagnifyGesture().onChanged { value in
                let z = pinchStart ?? session.zoom
                pinchStart = z
                session.zoom = min(3, max(0.35, z * Float(value.magnification)))
                session.orbit()
            }.onEnded { _ in pinchStart = nil })
            .overlay(alignment: .bottomTrailing) {
                HStack {
                    Image(systemName: "minus.magnifyingglass")
                    Slider(value: $session.zoom, in: 0.35...3).frame(width: 100)
                        .onChange(of: session.zoom) { session.orbit() }
                    Button { session.reset() } label: { Image(systemName: "viewfinder") }
                        .buttonStyle(.plain).help("Fit current pose")
                }.padding(12).background(.thinMaterial, in: Capsule()).padding(14)
            }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Text(session.model?.motionPath ?? "").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                Toggle("Smooth", isOn: $session.smooth)
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Blend joint poses between recorded frames during playback")
                Picker("Clip", selection: Binding(get: { session.clip.id }, set: { id in
                    if let clip = session.clips.first(where: { $0.id == id }) {
                        session.clip = clip
                        session.seek(clip.range.lowerBound)
                        session.reset()
                    }
                })) {
                    ForEach(session.clips) { clip in Text(clip.id).tag(clip.id) }
                }.frame(width: 185)
                Picker("Speed", selection: $session.speed) {
                    ForEach([0.25, 0.5, 1, 1.5, 2], id: \.self) { n in Text(n.formatted() + "×").tag(n) }
                }.labelsHidden().frame(width: 86)
            }
            HStack(spacing: 14) {
                Button { session.playing = false; session.step(-1) } label: { Image(systemName: "backward.frame.fill") }.help("Previous frame")
                Button { session.playing.toggle() } label: {
                    Image(systemName: session.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 22)
                }.keyboardShortcut(.space, modifiers: []).help("Play or pause")
                Button { session.playing = false; session.step(1) } label: { Image(systemName: "forward.frame.fill") }.help("Next frame")
                Slider(value: Binding(get: { Double(session.frame) }, set: { session.playing = false; session.seek(Int($0)) }),
                       in: Double(session.clip.range.lowerBound)...Double(session.clip.range.upperBound), step: 1)
                Text("\(session.frame) / \(session.clip.range.upperBound)").monospacedDigit().frame(width: 82, alignment: .trailing)
            }.buttonStyle(.plain)
        }.padding(.horizontal, 20).frame(height: 92)
    }
}

private struct AtlasView: View {
    let atlas: Atlas
    var body: some View {
        if let provider = CGDataProvider(data: Data(atlas.rgba) as CFData),
           let image = CGImage(width: atlas.atlasWidth, height: atlas.atlasHeight, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: atlas.atlasWidth*4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
            Image(decorative: image, scale: 1).resizable().interpolation(.none).scaledToFit().padding(20)
        }
    }
}
