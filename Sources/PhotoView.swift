import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Keeps the device photo the user picked. It is copied into PadLab's own folder on this Mac
/// and is never part of the app or the repository.
enum PhotoStore {
    static func url(_ kind: DeviceKind) -> URL {
        ConfigStore.url.deletingLastPathComponent().appendingPathComponent("photo-\(kind.rawValue)")
    }

    static func load(_ kind: DeviceKind) -> NSImage? { NSImage(contentsOf: url(kind)) }

    static func save(_ kind: DeviceKind, from source: URL) -> Bool {
        guard NSImage(contentsOf: source) != nil, let data = try? Data(contentsOf: source) else { return false }
        return (try? data.write(to: url(kind), options: .atomic)) != nil
    }

    static func remove(_ kind: DeviceKind) { try? FileManager.default.removeItem(at: url(kind)) }
}

extension DeviceKind {
    /// Where each button starts on a photo before you drag it into place (0...1).
    /// Starting positions match a straight-on photo of the device, framed tightly
    /// (Tartarus from above; Naga Hex V2 from the side, thumb buttons centred).
    func defaultSpot(_ usage: UInt32) -> CGPoint {
        let table: [UInt32: CGPoint]
        switch self {
        case .tartarusV2:
            table = [
                0x1E: CGPoint(x: 0.192, y: 0.141), 0x1F: CGPoint(x: 0.297, y: 0.109),
                0x20: CGPoint(x: 0.408, y: 0.102), 0x21: CGPoint(x: 0.516, y: 0.102),
                0x22: CGPoint(x: 0.621, y: 0.102), 0x2B: CGPoint(x: 0.211, y: 0.227),
                0x14: CGPoint(x: 0.313, y: 0.198), 0x1A: CGPoint(x: 0.416, y: 0.189),
                0x08: CGPoint(x: 0.521, y: 0.182), 0x15: CGPoint(x: 0.632, y: 0.177),
                0x39: CGPoint(x: 0.226, y: 0.318), 0x04: CGPoint(x: 0.326, y: 0.291),
                0x16: CGPoint(x: 0.426, y: 0.277), 0x07: CGPoint(x: 0.529, y: 0.273),
                0x09: CGPoint(x: 0.632, y: 0.266), 0xE1: CGPoint(x: 0.242, y: 0.405),
                0x1D: CGPoint(x: 0.337, y: 0.375), 0x1B: CGPoint(x: 0.439, y: 0.364),
                0x06: CGPoint(x: 0.537, y: 0.361),
                PseudoKey.scrollUp: CGPoint(x: 0.642, y: 0.386),
                PseudoKey.wheelClick: CGPoint(x: 0.642, y: 0.423),
                PseudoKey.scrollDown: CGPoint(x: 0.642, y: 0.459),
                0xE2: CGPoint(x: 0.782, y: 0.455),
                0x52: CGPoint(x: 0.837, y: 0.477), 0x51: CGPoint(x: 0.837, y: 0.564),
                0x50: CGPoint(x: 0.789, y: 0.520), 0x4F: CGPoint(x: 0.887, y: 0.520),
                0x2C: CGPoint(x: 0.826, y: 0.670),
            ]
        case .nagaHexV2:
            table = [
                0x20: CGPoint(x: 0.504, y: 0.301), 0x24: CGPoint(x: 0.604, y: 0.365),
                0x23: CGPoint(x: 0.625, y: 0.526), 0x22: CGPoint(x: 0.567, y: 0.647),
                0x21: CGPoint(x: 0.450, y: 0.647), 0x1E: CGPoint(x: 0.388, y: 0.532),
                0x1F: CGPoint(x: 0.408, y: 0.365),
            ]
        }
        return table[usage] ?? CGPoint(x: 0.5, y: 0.5)
    }
}

/// The device photo with a round, clickable marker on every button.
struct PhotoDiagram: View {
    @EnvironmentObject var state: AppState
    let kind: DeviceKind
    @Binding var selected: UInt32?
    @State private var image: NSImage?
    @State private var arranging = false
    @State private var dragging: [UInt32: CGPoint] = [:]

    var body: some View {
        VStack(spacing: 14) {
            if let img = image {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: 620, maxHeight: 470)
                    .overlay(GeometryReader { geo in
                        ForEach(kind.allKeys) { key in marker(key, in: geo.size) }
                    })
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(arranging ? Theme.green : Color.clear, lineWidth: 1))
                controls
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(Theme.dim)
                    Text("Choose a photo of your \(kind.name), for example one you took with your phone. PadLab keeps it on this Mac and puts clickable buttons on it.")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center).frame(maxWidth: 380)
                    Button("CHOOSE PHOTO…") { choose() }.buttonStyle(GreenButtonStyle(filled: true))
                }
                .frame(width: 520, height: 300)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5])))
            }
        }
        .onAppear { image = PhotoStore.load(kind) }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url = url else { return }
                DispatchQueue.main.async { use(url) }
            }
            return true
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button(arranging ? "DONE" : "ARRANGE BUTTONS") { arranging.toggle() }
                .buttonStyle(GreenButtonStyle(filled: arranging))
            if arranging {
                Text("Drag each marker onto its button.").font(.system(size: 12)).foregroundStyle(Theme.dim)
                Button("RESET POSITIONS") { setSpots(nil) }.buttonStyle(GreenButtonStyle())
            }
            Spacer()
            Button("CHANGE PHOTO…") { choose() }.buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                .kerning(1).foregroundStyle(Theme.dim)
            Button("REMOVE") {
                PhotoStore.remove(kind)
                image = nil
                arranging = false
            }
            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).kerning(1).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: 620)
    }

    private func spot(_ usage: UInt32) -> CGPoint {
        if let p = dragging[usage] { return p }
        if let v = state.config[kind].photoSpots?[DeviceConfig.key(usage)], v.count == 2 {
            return CGPoint(x: v[0], y: v[1])
        }
        return kind.defaultSpot(usage)
    }

    private func setSpots(_ spots: [String: [Double]]?) {
        var dc = state.config[kind]
        dc.photoSpots = spots
        state.config[kind] = dc
    }

    @ViewBuilder
    private func marker(_ key: PhysicalKey, in size: CGSize) -> some View {
        let p = spot(key.usage)
        let action = state.binding(kind, key.usage)
        let isSel = selected == key.usage
        let dot = PhotoMarker(label: markerLabel(key), changed: action != nil, selected: isSel)
            .position(x: p.x * size.width, y: p.y * size.height)
            .help(action.map { "\(key.label): \($0.display)" } ?? "\(key.label): \(KeyCatalog.name(key.usage))")
        if arranging {
            dot.gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    selected = key.usage
                    dragging[key.usage] = CGPoint(x: min(1, max(0, v.location.x / size.width)),
                                                  y: min(1, max(0, v.location.y / size.height)))
                }
                .onEnded { _ in
                    guard let p = dragging.removeValue(forKey: key.usage) else { return }
                    var spots = state.config[kind].photoSpots ?? [:]
                    spots[DeviceConfig.key(key.usage)] = [p.x, p.y]
                    setSpots(spots)
                })
        } else {
            dot.onTapGesture { selected = key.usage }
        }
    }

    private func markerLabel(_ key: PhysicalKey) -> String {
        switch key.usage {
        case PseudoKey.scrollUp: return "▲"
        case PseudoKey.scrollDown: return "▼"
        case PseudoKey.wheelClick: return "●"
        case 0x52 where kind == .tartarusV2: return "↑"
        case 0x51 where kind == .tartarusV2: return "↓"
        case 0x50 where kind == .tartarusV2: return "←"
        case 0x4F where kind == .tartarusV2: return "→"
        case 0xE2 where kind == .tartarusV2: return "T"
        default: return key.label
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a photo of your \(kind.name)"
        if panel.runModal() == .OK, let url = panel.url { use(url) }
    }

    private func use(_ url: URL) {
        guard PhotoStore.save(kind, from: url) else { return }
        image = PhotoStore.load(kind)
        arranging = true   // first time: put the markers where the buttons are
    }
}

struct PhotoMarker: View {
    let label: String
    let changed: Bool
    let selected: Bool

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(selected ? Color.black : (changed ? Theme.green : Color.white))
            .frame(width: 26, height: 26)
            .background(Circle().fill(selected ? Theme.green : Color.black.opacity(0.72)))
            .overlay(Circle().stroke(changed || selected ? Theme.green : Color.white.opacity(0.7), lineWidth: 1.5))
            .shadow(color: selected ? Theme.green.opacity(0.8) : .black.opacity(0.6), radius: selected ? 8 : 3)
            .contentShape(Circle())
    }
}
