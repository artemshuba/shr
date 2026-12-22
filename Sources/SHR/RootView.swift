import SwiftUI
import DiscKit

struct RootView: View {
    let session: Session
    @State private var search = ""
    private let accent = Color(red: 0.73, green: 0.82, blue: 0.66)

    var body: some View {
        Group {
            if let library = session.library, let content = session.content {
                HStack(spacing: 0) {
                    sidebar(library)
                    Divider()
                    switch content {
                    case .model(let inspector):
                        InspectorView(session: inspector, export: session.export)
                    case .location(let location):
                        LocationView(session: location, host: session)
                            .id(location.map.location)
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
        .alert("SHR", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("OK") { session.error = nil }
        } message: { Text(session.error ?? "") }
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
                    } label: {
                        Label(place.rawValue, systemImage: place == .cafe ? "cup.and.saucer" : "building.2")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                            .background(session.selectedLocation == place ? accent.opacity(0.22) : .clear,
                                        in: .rect(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 10)
            Divider()
            TextField("Filter models", text: $search).textFieldStyle(.roundedBorder).padding(.horizontal, 12)
            Text("MODELS    \(library.names.count)").font(.caption.bold()).tracking(1.2)
                .foregroundStyle(.secondary).padding(.horizontal, 16)
            List(selection: Binding<String?>(get: { session.selectedModel }, set: { if let name = $0 { session.select(name) } })) {
                ForEach(library.names.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { name in
                    Label(name, systemImage: "cube").font(.system(.body, design: .monospaced)).tag(name)
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
        }.frame(width: 208)
    }
}
