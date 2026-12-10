import AppKit
import SwiftUI

// MARK: - Window: device tabs on top, section tabs below, status bar at the bottom

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @State private var device: DeviceKind = .tartarusV2
    @State private var section = 0          // 0 customize, 1 lighting
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if showSettings {
                SettingsView()
            } else {
                sectionBar
                Group {
                    if section == 0 { KeysView(kind: device) } else { LightingView(kind: device) }
                }
                .id("\(device.rawValue)-\(section)")
            }
            statusBar
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .tint(Theme.green)
        .preferredColorScheme(.dark)
    }

    private var topBar: some View {
        HStack(alignment: .bottom, spacing: 34) {
            Text("PADLAB")
                .font(.system(size: 15, weight: .heavy))
                .kerning(3)
                .foregroundStyle(Theme.green)
                .padding(.bottom, 9)
            ForEach(DeviceKind.allCases) { kind in
                UnderlineTab(title: kind.name, selected: !showSettings && device == kind, size: 14,
                             dot: state.connected.contains(kind) ? Theme.green : Theme.line) {
                    device = kind
                    showSettings = false
                }
            }
            Spacer()
            Button { showSettings.toggle() } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(showSettings ? Theme.green : Theme.dim)
                    if !state.accessibilityOK || !state.inputMonitoringOK {
                        Circle().fill(Theme.warn).frame(width: 7, height: 7).offset(x: 3, y: -2)
                    }
                }
            }
            .buttonStyle(.plain)
            .help("Settings and permissions")
            .padding(.bottom, 9)
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .background(Theme.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var sectionBar: some View {
        HStack(spacing: 28) {
            UnderlineTab(title: "Customize", selected: section == 0) { section = 0 }
            UnderlineTab(title: "Lighting", selected: section == 1) { section = 1 }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var statusBar: some View {
        HStack(spacing: 18) {
            ForEach(DeviceKind.allCases) { kind in
                HStack(spacing: 6) {
                    Circle().fill(state.connected.contains(kind) ? Theme.green : Theme.line).frame(width: 6, height: 6)
                    Text("\(kind.name): \(state.connected.contains(kind) ? "connected" : "not connected")")
                }
            }
            if !state.keyWarnings.isEmpty {
                Label("\(state.keyWarnings.count) to check", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.warn)
            }
            Spacer()
            Button("Reapply") { state.reapplyAll() }.buttonStyle(.plain).foregroundStyle(Theme.green)
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.dim)
        .padding(.horizontal, 24)
        .padding(.vertical, 7)
        .background(Theme.bar)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

// MARK: - Keys

struct KeysView: View {
    @EnvironmentObject var state: AppState
    let kind: DeviceKind
    @State private var selected: UInt32?

    private var extraKeys: [UInt32] {
        let layout = Set(kind.allKeys.map(\.usage))
        var extra = state.config[kind].parsedBindings.map { $0.0 }.filter { !layout.contains($0) }
        if let s = selected, !layout.contains(s), !extra.contains(s) { extra.append(s) }
        return extra
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !state.keyWarnings.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(state.keyWarnings, id: \.self) { w in
                                Label(w, systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12)).foregroundStyle(Theme.warn)
                            }
                        }
                    }
                    HStack(spacing: 0) {
                        Spacer()
                        HStack(spacing: 0) {
                            viewToggle("Layout", photo: false)
                            viewToggle("Photo", photo: true)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
                    }
                    HStack {
                        Spacer(minLength: 0)
                        if state.config[kind].usePhoto == true {
                            PhotoDiagram(kind: kind, selected: $selected)
                        } else {
                            diagram
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    if !extraKeys.isEmpty {
                        CapsLabel(text: "Other keys", size: 11)
                        HStack {
                            ForEach(extraKeys, id: \.self) { u in
                                KeyCap(top: KeyCatalog.name(u), bottom: state.binding(kind, u)?.display,
                                       changed: state.binding(kind, u) != nil,
                                       selected: selected == u) { selected = u }
                            }
                        }
                    }
                    HStack(spacing: 12) {
                        Button {
                            state.detecting = state.detecting == kind ? nil : kind
                        } label: {
                            Label(state.detecting == kind ? "PRESS A KEY ON THE DEVICE…" : "DETECT KEY",
                                  systemImage: "dot.radiowaves.left.and.right")
                        }
                        .buttonStyle(GreenButtonStyle(filled: state.detecting == kind))
                        .disabled(!state.inputMonitoringOK)
                        if !state.inputMonitoringOK {
                            Text("Needs Input Monitoring (see Settings).").font(.caption).foregroundStyle(Theme.dim)
                        }
                        Spacer()
                        Button("RESET ALL KEYS") { state.resetBindings(kind) }
                            .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).kerning(1)
                            .foregroundStyle(Theme.dim)
                    }
                    Text("Click a key to change what it does. Keys you haven't changed keep their normal behaviour.")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                .padding(24)
            }
            Rectangle().fill(Theme.line).frame(width: 1)
            Group {
                if let u = selected {
                    KeyEditor(kind: kind, usage: u, label: kind.allKeys.first { $0.usage == u }?.label)
                        .id("\(kind.rawValue)-\(u)")
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "cursorarrow.click.2").font(.system(size: 30)).foregroundStyle(Theme.dim)
                        CapsLabel(text: "Select a key", size: 12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(width: 320)
            .background(Theme.panel)
        }
        .onReceive(state.$detectedKey) { hit in
            if let hit = hit, hit.0 == kind { selected = hit.1 }
        }
    }

    private func viewToggle(_ title: String, photo: Bool) -> some View {
        let on = (state.config[kind].usePhoto == true) == photo
        return Button {
            var dc = state.config[kind]
            dc.usePhoto = photo
            state.config[kind] = dc
        } label: {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).kerning(0.8)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .foregroundStyle(on ? Color.black : Theme.dim)
                .background(on ? Theme.green : Theme.raised)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var diagram: some View {
        switch kind {
        case .tartarusV2: tartarusDiagram
        case .nagaHexV2: hexDiagram
        }
    }

    // Laid out like the real keypad: 4 rows of keys, the scroll wheel where key 20 would be,
    // and the thumb module (thumb button, D-pad, key 20 paddle) on the right.
    private var tartarusDiagram: some View {
        let rows = kind.layout
        return HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<3, id: \.self) { r in
                    HStack(spacing: 8) { ForEach(rows[r]) { cap($0) } }
                }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(rows[3]) { cap($0) }
                    scrollWheel.frame(width: 66)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line, lineWidth: 1))

            VStack(spacing: 10) {
                if let t = kind.key("Thumb") {
                    cap(t, width: 62, height: 62, radius: 31, title: "Thumb")
                }
                dpad
                if let k20 = kind.key("20") {
                    cap(k20, width: 96, height: 62, radius: 14)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line, lineWidth: 1))
            .padding(.top, 60)
        }
    }

    private var scrollWheel: some View {
        VStack(spacing: 4) {
            if let up = kind.key("Scroll ↑") { cap(up, width: 50, height: 40, radius: 20, title: "▲") }
            if let click = kind.key("Click") { cap(click, width: 50, height: 40, radius: 8, title: "Click") }
            if let down = kind.key("Scroll ↓") { cap(down, width: 50, height: 40, radius: 20, title: "▼") }
        }
        .padding(.vertical, 6)
        .frame(width: 62)
        .background(Capsule().fill(Color.black))
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
    }

    private var dpad: some View {
        let s: CGFloat = 50
        return ZStack {
            Circle().fill(Color.black).frame(width: 168, height: 168)
                .overlay(Circle().stroke(Theme.line, lineWidth: 1))
            if let k = kind.key("D-pad ↑") { cap(k, width: s, height: s, radius: s / 2, title: "▲").offset(y: -55) }
            if let k = kind.key("D-pad ↓") { cap(k, width: s, height: s, radius: s / 2, title: "▼").offset(y: 55) }
            if let k = kind.key("D-pad ←") { cap(k, width: s, height: s, radius: s / 2, title: "◀").offset(x: -55) }
            if let k = kind.key("D-pad →") { cap(k, width: s, height: s, radius: s / 2, title: "▶").offset(x: 55) }
        }
        .frame(width: 172, height: 172)
        .help("Diagonals press two arrows at once, so they follow the two arrow settings.")
    }

    // Laid out like the real thumb wheel: 3 at the top, then clockwise 7, 6, 5, 4, 1, 2.
    private var hexDiagram: some View {
        let order = ["3", "7", "6", "5", "4", "1", "2"]
        let r: CGFloat = 112
        return VStack(alignment: .leading) {
            CapsLabel(text: "Side thumb wheel", size: 11)
            ZStack {
                Circle().fill(Theme.panel).frame(width: 300, height: 300)
                    .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                Circle().fill(Color.black).frame(width: 120, height: 120)
                    .overlay(Circle().stroke(Theme.green.opacity(0.5), lineWidth: 2))
                    .overlay(CapsLabel(text: "Thumb rest", size: 9))
                ForEach(Array(order.enumerated()), id: \.offset) { i, label in
                    let angle = -Double.pi / 2 + Double(i) * 2 * .pi / 7
                    if let key = kind.key(label) {
                        cap(key, width: 66, height: 66, radius: 33)
                            .offset(x: CGFloat(cos(angle)) * r, y: CGFloat(sin(angle)) * r)
                    }
                }
            }
            .frame(width: 320, height: 320)
        }
    }

    private func cap(_ key: PhysicalKey, width: CGFloat = 66, height: CGFloat = 54,
                     radius: CGFloat = 9, title: String? = nil) -> some View {
        let b = state.binding(kind, key.usage)
        let isWheel = PseudoKey.all.contains(key.usage)
        return KeyCap(top: title ?? key.label,
                      bottom: b?.display ?? (isWheel ? nil : KeyCatalog.name(key.usage)),
                      changed: b != nil,
                      selected: selected == key.usage,
                      width: width, height: height, radius: radius) { selected = key.usage }
    }
}

struct KeyCap: View {
    let top: String
    var bottom: String?
    var changed = false
    let selected: Bool
    var width: CGFloat = 66
    var height: CGFloat = 54
    var radius: CGFloat = 9
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(top).font(.system(size: 10, weight: .semibold)).kerning(0.8)
                    .foregroundStyle(selected ? Theme.green : Theme.dim)
                if let bottom = bottom {
                    Text(bottom).font(.system(size: 12, weight: changed ? .bold : .regular))
                        .foregroundStyle(changed ? Theme.green : Theme.text)
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .padding(.horizontal, 3)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: radius)
                .fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .stroke(selected ? Theme.green : (changed ? Theme.green.opacity(0.45) : Theme.line),
                        lineWidth: selected ? 2 : 1))
            .shadow(color: selected ? Theme.green.opacity(0.55) : .clear, radius: 7)
            .contentShape(RoundedRectangle(cornerRadius: radius))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Key editor

final class ShortcutRecorder: ObservableObject {
    @Published var recording = false
    private var monitor: Any?
    var onRecord: ((UInt32, Mods) -> Void)?

    func start() {
        stop()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            guard let self = self else { return e }
            guard let def = KeyCatalog.byKeyCode[CGKeyCode(e.keyCode)] else { return nil }
            self.onRecord?(def.usage, Mods(e.modifierFlags))
            self.stop()
            return nil
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = false
    }

    deinit { if let m = monitor { NSEvent.removeMonitor(m) } }
}

struct KeyEditor: View {
    @EnvironmentObject var state: AppState
    let kind: DeviceKind
    let usage: UInt32
    let label: String?
    @StateObject private var recorder = ShortcutRecorder()

    private enum Mode: String, CaseIterable { case normal = "Default", key = "Key / shortcut", disabled = "Disabled" }

    private var action: KeyAction? { state.binding(kind, usage) }
    private var isWheel: Bool { PseudoKey.all.contains(usage) }

    private var title: String {
        guard let l = label else { return KeyCatalog.name(usage) }
        if isWheel { return KeyCatalog.name(usage) }
        if l == "Thumb" { return "Thumb button" }
        if l.allSatisfy(\.isNumber) { return kind == .nagaHexV2 ? "Button \(l)" : "Key \(l)" }
        return l
    }

    private var modeBinding: Binding<Mode> {
        Binding(
            get: {
                guard let a = action else { return .normal }
                return a.kind == .disabled ? .disabled : .key
            },
            set: { m in
                switch m {
                case .normal: state.setBinding(kind, usage, nil)
                case .disabled: state.setBinding(kind, usage, KeyAction(kind: .disabled))
                case .key: state.setBinding(kind, usage, KeyAction(kind: .key, target: PseudoKey.defaultTarget(for: usage), mods: []))
                }
            })
    }

    private func update(_ f: (inout KeyAction) -> Void) {
        var a = action ?? KeyAction(kind: .key, target: PseudoKey.defaultTarget(for: usage))
        f(&a)
        state.setBinding(kind, usage, a)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    CapsLabel(text: title, size: 16, color: Theme.text)
                    Text(isWheel ? "\(KeyCatalog.name(usage)) works normally by default"
                                 : "Sends \(KeyCatalog.name(usage)) by default")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                }

                HStack(spacing: 0) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        let on = modeBinding.wrappedValue == m
                        Button { modeBinding.wrappedValue = m } label: {
                            Text(m == .key ? "KEY / SHORTCUT" : m.rawValue.uppercased())
                                .font(.system(size: 10, weight: .semibold)).kerning(0.8)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .foregroundStyle(on ? Color.black : Theme.dim)
                                .background(on ? Theme.green : Theme.raised)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))

                if let a = action, a.kind == .key {
                    Panel(title: "Sends") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(a.display).font(.system(size: 28, weight: .bold))
                                .foregroundStyle(Theme.green)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black))

                            Button {
                                if recorder.recording { recorder.stop() } else {
                                    recorder.onRecord = { u, m in update { $0.target = u; $0.mods = m } }
                                    recorder.start()
                                }
                            } label: {
                                Label(recorder.recording ? "PRESS NOW… (CLICK TO CANCEL)" : "RECORD FROM KEYBOARD",
                                      systemImage: recorder.recording ? "record.circle.fill" : "record.circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(GreenButtonStyle(filled: recorder.recording))

                            Picker("Key", selection: Binding(get: { a.target }, set: { v in update { $0.target = v } })) {
                                ForEach(KeyCatalog.groups, id: \.self) { g in
                                    Section(g) {
                                        ForEach(KeyCatalog.all.filter { $0.group == g }) { k in
                                            Text(k.name).tag(k.usage)
                                        }
                                    }
                                }
                            }

                            HStack(spacing: 6) {
                                CapsLabel(text: "With", size: 10)
                                Spacer()
                                ForEach(0..<Mods.ordered.count, id: \.self) { i in
                                    let m = Mods.ordered[i].0
                                    let on = a.mods.contains(m)
                                    Button {
                                        update { if on { $0.mods.remove(m) } else { $0.mods.insert(m) } }
                                    } label: {
                                        Text(Mods.ordered[i].3).font(.system(size: 15, weight: .semibold))
                                            .frame(width: 38, height: 30)
                                            .foregroundStyle(on ? Color.black : Theme.text)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Theme.green : Theme.raised))
                                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if a.needsTap(for: usage) && !state.accessibilityOK {
                        accessibilityNote
                    } else if usage == PseudoKey.scrollUp || usage == PseudoKey.scrollDown {
                        Text("Each notch of the wheel presses this once. Handled by PadLab while it's running.")
                            .font(.caption).foregroundStyle(Theme.dim)
                    } else if a.needsTap(for: usage) {
                        Text("Shortcut: handled by PadLab while it's running.").font(.caption).foregroundStyle(Theme.dim)
                    } else {
                        Text((state.remapRoute[kind] ?? "").hasPrefix("Handled by PadLab")
                             ? "Remap: handled by PadLab while it's running."
                             : "Simple remap: handled by macOS itself.")
                            .font(.caption).foregroundStyle(Theme.dim)
                    }
                } else if action?.kind == .disabled && !state.accessibilityOK {
                    accessibilityNote
                }
                Spacer()
            }
            .padding(20)
        }
        .onDisappear { recorder.stop() }
    }

    private var accessibilityNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Needs Accessibility permission", systemImage: "lock.shield").foregroundStyle(Theme.warn)
            Button("GRANT ACCESSIBILITY") { state.requestAccessibility() }.buttonStyle(GreenButtonStyle())
        }
    }
}

// MARK: - Lighting

struct LightingView: View {
    @EnvironmentObject var state: AppState
    let kind: DeviceKind

    private var cfg: LightingConfig { state.config[kind].lighting }

    private func bind<T>(_ kp: WritableKeyPath<LightingConfig, T>) -> Binding<T> {
        Binding(get: { cfg[keyPath: kp] }, set: { v in
            var c = cfg
            c[keyPath: kp] = v
            state.setLighting(kind, c)
        })
    }

    private func colorBinding(_ kp: WritableKeyPath<LightingConfig, RGB>) -> Binding<Color> {
        Binding(get: { cfg[keyPath: kp].color }, set: { v in
            var c = cfg
            c[keyPath: kp] = RGB(v)
            state.setLighting(kind, c)
        })
    }

    private func zoneBinding(_ i: Int) -> Binding<Color> {
        Binding(get: { cfg.zoneColors[i].color }, set: { v in
            var c = cfg
            c.zoneColors[i] = RGB(v)
            state.setLighting(kind, c)
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            LightingPreview(kind: kind, cfg: cfg)
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .background(Theme.panel)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            form
        }
    }

    private var form: some View {
        Form {
            Section {
                Picker("Effect", selection: bind(\.effect)) {
                    ForEach(kind.supportedEffects) { Text($0.title).tag($0) }
                }
                Slider(value: bind(\.brightness), in: 0...1) { Text("Brightness") }
            }

            if kind == .tartarusV2 { tartarusOptions } else { hexOptions }

            Section {
                HStack {
                    Text(state.lightingStatus[kind] ?? "").foregroundStyle(Theme.dim)
                    Spacer()
                    Button("APPLY AGAIN") { state.applyLighting(kind) }.buttonStyle(GreenButtonStyle())
                }
            } footer: {
                Text(kind == .tartarusV2
                     ? "The keypad stores its effect, so it keeps it even when PadLab isn't running."
                     : "The mouse stores its effects, so they stay on even when PadLab isn't running.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
    }

    @ViewBuilder private var tartarusOptions: some View {
        switch cfg.effect {
        case .staticColor:
            Section { ColorPicker("Colour", selection: colorBinding(\.color), supportsOpacity: false) }
        case .breathing:
            Section {
                Picker("Colours", selection: bind(\.breathMode)) {
                    Text("Random").tag(0); Text("One colour").tag(1); Text("Two colours").tag(2)
                }
                if cfg.breathMode >= 1 {
                    ColorPicker("Colour", selection: colorBinding(\.color), supportsOpacity: false)
                }
                if cfg.breathMode == 2 {
                    ColorPicker("Second colour", selection: colorBinding(\.secondColor), supportsOpacity: false)
                }
            }
        case .wave:
            Section {
                Picker("Direction", selection: bind(\.waveDirection)) {
                    Text("Left to right").tag(1); Text("Right to left").tag(2)
                }
            }
        case .reactive:
            Section {
                ColorPicker("Colour", selection: colorBinding(\.color), supportsOpacity: false)
                Picker("Fade time", selection: bind(\.reactiveSpeed)) {
                    Text("Short").tag(1); Text("Medium").tag(2); Text("Long").tag(3); Text("Longest").tag(4)
                }
            }
        default: EmptyView()
        }
    }

    @ViewBuilder private var hexOptions: some View {
        switch cfg.effect {
        case .staticColor, .breathing, .reactive:
            Section("Colours") {
                if cfg.effect == .breathing {
                    Picker("Breathing", selection: bind(\.breathMode)) {
                        Text("Random").tag(0); Text("One colour").tag(1); Text("Two colours").tag(2)
                    }
                }
                if !(cfg.effect == .breathing && cfg.breathMode == 0) {
                    Toggle("Same colour for all zones", isOn: bind(\.linkZones))
                    if cfg.linkZones {
                        ColorPicker("Colour", selection: zoneBinding(0), supportsOpacity: false)
                    } else {
                        ForEach(0..<3, id: \.self) { i in
                            ColorPicker(kind.lightingZones[i], selection: zoneBinding(i), supportsOpacity: false)
                        }
                    }
                }
                if cfg.effect == .breathing && cfg.breathMode == 2 {
                    ColorPicker("Second colour", selection: colorBinding(\.secondColor), supportsOpacity: false)
                }
                if cfg.effect == .reactive {
                    Picker("Fade time", selection: bind(\.reactiveSpeed)) {
                        Text("Short").tag(1); Text("Medium").tag(2); Text("Long").tag(3); Text("Longest").tag(4)
                    }
                }
            }
        default: EmptyView()
        }
    }
}

/// A small glowing picture of the device in its current colours.
struct LightingPreview: View {
    let kind: DeviceKind
    let cfg: LightingConfig

    private var off: Bool { cfg.effect == .off }
    private var spectrum: [Color] {
        [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red]
    }
    private func zone(_ i: Int) -> Color {
        if off { return Color(hex: 0x222222) }
        let c = cfg.linkZones ? (cfg.zoneColors.first ?? cfg.color) : cfg.zoneColors[i]
        return c.color.opacity(0.35 + 0.65 * cfg.brightness)
    }

    var body: some View {
        HStack(spacing: 30) {
            switch kind {
            case .tartarusV2:
                let fill: AnyShapeStyle = off ? AnyShapeStyle(Color(hex: 0x222222))
                    : (cfg.effect == .spectrum || cfg.effect == .wave)
                        ? AnyShapeStyle(LinearGradient(colors: spectrum, startPoint: .leading, endPoint: .trailing))
                        : AnyShapeStyle(cfg.color.color.opacity(0.35 + 0.65 * cfg.brightness))
                VStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { r in
                        HStack(spacing: 5) {
                            ForEach(0..<(r == 3 ? 4 : 5), id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 4).fill(Color.black)
                                    .frame(width: 26, height: 22)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(fill, lineWidth: 2))
                            }
                        }
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black))
                .shadow(color: off ? .clear : cfg.color.color.opacity(0.5), radius: 14)
            case .nagaHexV2:
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 8) {
                        Circle().fill(cfg.effect == .spectrum && !off
                                      ? AnyShapeStyle(AngularGradient(colors: spectrum, center: .center))
                                      : AnyShapeStyle(zone(i)))
                            .frame(width: 48, height: 48)
                            .shadow(color: off ? .clear : zone(i), radius: 12)
                        CapsLabel(text: kind.lightingZones[i], size: 10)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                CapsLabel(text: cfg.effect.title, size: 14, color: Theme.text)
                Text(off ? "Lights off" : "Brightness \(Int((cfg.brightness * 100).rounded()))%")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section {
                permissionRow("Input Monitoring", ok: state.inputMonitoringOK,
                              why: "Lets PadLab talk to the devices for lighting, and detect which key you press.",
                              action: state.requestInputMonitoring)
                permissionRow("Accessibility", ok: state.accessibilityOK,
                              why: "Needed for shortcuts (key combos) and disabled keys. Simple remaps work without it.",
                              action: state.requestAccessibility)
            } header: {
                Text("Permissions")
            } footer: {
                Text("After you allow PadLab in System Settings, it may need a restart. If you rebuild the app, macOS may ask again.")
            }

            Section("Behaviour") {
                Toggle("Open PadLab at login", isOn: Binding(get: { state.launchAtLogin },
                                                            set: { state.setLaunchAtLogin($0) }))
                Toggle("Compatibility mode for shortcuts", isOn: Binding(
                    get: { state.config.compatibilityMode },
                    set: { state.config.compatibilityMode = $0 }))
                Text("Turn this on if shortcuts also fire when you press the same key on your normal keyboard. Shortcut keys are then routed through F13–F20, so up to 8 keys in total can have shortcuts.")
                    .font(.caption).foregroundStyle(Theme.dim)
            }

            Section("Status") {
                LabeledContent("Shortcut engine", value: state.tapRunning ? "Running" : "Off (no shortcuts set, or no permission)")
                LabeledContent("Device detection", value: state.deviceDetectionAvailable ? "Available" : "Unavailable: use Compatibility mode")
                ForEach(DeviceKind.allCases) { kind in
                    LabeledContent(kind.name, value: state.hid.interfaceSummary(kind))
                    LabeledContent("\(kind.name) key remaps", value: state.remapRoute[kind] ?? "–")
                }
                Button("Reapply keys and lighting") { state.reapplyAll() }
            }

            Section("Diagnostics") {
                Toggle("Show which device each key press comes from", isOn: $state.diagnosticsOn)
                if state.diagnosticsOn {
                    if let e = state.lastKeyEvent {
                        LabeledContent("Last key", value: "\(e.keyName) from \(e.sender)")
                    } else {
                        Text(state.accessibilityOK ? "Press any key…" : "Needs Accessibility permission.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
    }

    private func permissionRow(_ name: String, ok: Bool, why: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Theme.green : Theme.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(why).font(.caption).foregroundStyle(Theme.dim)
            }
            Spacer()
            if !ok { Button("Allow…", action: action) }
        }
    }
}
