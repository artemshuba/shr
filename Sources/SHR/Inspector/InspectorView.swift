import SwiftUI
import DiscKit
import SHRRendering

struct InspectorView: View {
    @Bindable var session: ModelInspector
    let export: () -> Void
    @State private var dragStart: SIMD2<Float>?
    @State private var pinchStart: Float?

    var body: some View {
        let model = session.model
        VStack(spacing: 0) {
            header(model)
            Divider()
            if session.showTexture {
                AtlasView(atlas: model.atlas)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                Text("\(model.texturePath)    /    \(model.atlas.width) × \(model.atlas.height)    /    4 bpp    /    \(model.atlas.palettes) palettes")
                    .font(.system(.body, design: .monospaced)).frame(height: 76)
            } else {
                modelViewport(session.stage)
                Divider()
                controls
            }
        }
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
            Button { export() } label: { Image(systemName: "camera") }
                .help("Save model frame").disabled(session.showTexture)
        }.padding(.horizontal, 20).frame(height: 70)
    }

    private func modelViewport(_ stage: Stage) -> some View {
        stage.viewport(continuous: session.playing)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                Text(session.model.motionPath).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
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
