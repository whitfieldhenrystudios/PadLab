import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Devices

struct PhysicalKey: Hashable, Identifiable {
    let label: String       // printed label, e.g. "07"
    let usage: UInt32       // HID usage the key sends out of the box
    var id: UInt32 { usage }
}

enum DeviceKind: String, Codable, CaseIterable, Identifiable {
    case tartarusV2
    case nagaHexV2

    static let vendorID = 0x1532

    var id: String { rawValue }

    var name: String {
        switch self {
        case .tartarusV2: return "Tartarus V2"
        case .nagaHexV2: return "Naga Hex V2"
        }
    }

    var symbol: String {
        switch self {
        case .tartarusV2: return "keyboard"
        case .nagaHexV2: return "computermouse"
        }
    }

    var productID: Int {
        switch self {
        case .tartarusV2: return 0x022B
        case .nagaHexV2: return 0x0050
        }
    }

    /// USB interface that takes control reports (openrazer: kbd default 0x02, mouse 0x00).
    var controlInterface: Int {
        switch self {
        case .tartarusV2: return 2
        case .nagaHexV2: return 0
        }
    }

    /// Transaction ID the device firmware expects (from the openrazer driver).
    var transactionID: UInt8 {
        switch self {
        case .tartarusV2: return 0x1F
        case .nagaHexV2: return 0x3F
        }
    }

    /// Rows of keys as the device sends them out of the box.
    /// If a key sends something else on your unit, use "Detect key" in the app.
    var layout: [[PhysicalKey]] {
        switch self {
        case .tartarusV2:
            let rows: [[UInt32]] = [
                [0x1E, 0x1F, 0x20, 0x21, 0x22],   // 1 2 3 4 5
                [0x2B, 0x14, 0x1A, 0x08, 0x15],   // Tab Q W E R
                [0x39, 0x04, 0x16, 0x07, 0x09],   // Caps A S D F
                [0xE1, 0x1D, 0x1B, 0x06],         // Shift Z X C (the scroll wheel sits where 20 would be)
            ]
            var out: [[PhysicalKey]] = []
            var n = 1
            for r in rows {
                out.append(r.map { u in
                    defer { n += 1 }
                    return PhysicalKey(label: String(format: "%02d", n), usage: u)
                })
            }
            out.append([
                PhysicalKey(label: "20", usage: 0x2C),        // big thumb paddle: Space
                PhysicalKey(label: "Thumb", usage: 0xE2),     // round button above the D-pad: Option
                PhysicalKey(label: "D-pad ↑", usage: 0x52),
                PhysicalKey(label: "D-pad ↓", usage: 0x51),
                PhysicalKey(label: "D-pad ←", usage: 0x50),
                PhysicalKey(label: "D-pad →", usage: 0x4F),
            ])
            out.append([
                PhysicalKey(label: "Scroll ↑", usage: PseudoKey.scrollUp),
                PhysicalKey(label: "Scroll ↓", usage: PseudoKey.scrollDown),
                PhysicalKey(label: "Click", usage: PseudoKey.wheelClick),
            ])
            return out
        case .nagaHexV2:
            return [(0..<7).map { i in PhysicalKey(label: "\(i + 1)", usage: 0x1E + UInt32(i)) }]
        }
    }

    var allKeys: [PhysicalKey] { layout.flatMap { $0 } }

    func key(_ label: String) -> PhysicalKey? { allKeys.first { $0.label == label } }

    var supportedEffects: [LightEffect] {
        switch self {
        case .tartarusV2: return [.off, .staticColor, .breathing, .spectrum, .wave, .reactive]
        case .nagaHexV2: return [.off, .staticColor, .breathing, .spectrum, .reactive]
        }
    }

    var lightingZones: [String] {
        switch self {
        case .tartarusV2: return ["Backlight"]
        case .nagaHexV2: return ["Logo", "Scroll wheel", "Thumb wheel"]
        }
    }
}

// MARK: - Key bindings

struct KeyAction: Codable, Hashable {
    enum Kind: String, Codable { case key, disabled }
    var kind: Kind = .key
    var target: UInt32 = 0x04
    var mods: Mods = []

    /// A shortcut (needs the event tap); a plain key goes through the system key remapper.
    var needsTap: Bool { kind == .disabled || !mods.isEmpty }

    /// Scroll wheel actions always go through PadLab, even plain keys.
    func needsTap(for source: UInt32) -> Bool { PseudoKey.all.contains(source) || needsTap }

    var display: String {
        switch kind {
        case .disabled: return "Disabled"
        case .key: return mods.symbols + KeyCatalog.name(target)
        }
    }
}

// MARK: - Lighting

enum LightEffect: String, Codable, CaseIterable, Identifiable {
    case off, staticColor, breathing, spectrum, wave, reactive
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .staticColor: return "Static"
        case .breathing: return "Breathing"
        case .spectrum: return "Spectrum cycle"
        case .wave: return "Wave"
        case .reactive: return "Reactive"
        }
    }
}

struct RGB: Codable, Hashable {
    var r: UInt8, g: UInt8, b: UInt8

    static let razerGreen = RGB(r: 0x44, g: 0xD6, b: 0x2C)

    init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        func c(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        self.init(r: c(ns.redComponent), g: c(ns.greenComponent), b: c(ns.blueComponent))
    }

    var color: Color {
        Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }

    func scaled(_ f: Double) -> RGB {
        let k = max(0, min(1, f))
        return RGB(r: UInt8(Double(r) * k), g: UInt8(Double(g) * k), b: UInt8(Double(b) * k))
    }

    static func hue(_ h: Double) -> RGB {
        let c = NSColor(calibratedHue: CGFloat(h.truncatingRemainder(dividingBy: 1)), saturation: 1, brightness: 1, alpha: 1)
            .usingColorSpace(.sRGB) ?? .red
        return RGB(r: UInt8(c.redComponent * 255), g: UInt8(c.greenComponent * 255), b: UInt8(c.blueComponent * 255))
    }
}

struct LightingConfig: Codable, Equatable {
    var effect: LightEffect = .staticColor
    var color: RGB = .razerGreen
    var secondColor: RGB = RGB(r: 0x00, g: 0x60, b: 0xFF)
    var breathMode: Int = 1            // 0 random, 1 single, 2 dual (Tartarus)
    var waveDirection: Int = 1         // 1 or 2
    var reactiveSpeed: Int = 2         // 1 (short) ... 4 (long)
    var brightness: Double = 1.0       // 0...1
    var zoneColors: [RGB] = [.razerGreen, .razerGreen, .razerGreen]
    var linkZones: Bool = true
    var animationSeconds: Double = 4   // software effects (Naga Hex V2)
}

struct DeviceConfig: Codable, Equatable {
    var bindings: [String: KeyAction] = [:]   // key: source HID usage in hex, e.g. "1E"
    var lighting = LightingConfig()
    /// Photo view: show the user's own picture of the device with buttons placed on it.
    var usePhoto: Bool?
    /// Button positions on the photo, 0...1 across and down, keyed like `bindings`.
    var photoSpots: [String: [Double]]?

    static func key(_ usage: UInt32) -> String { String(format: "%02X", usage) }

    func binding(_ usage: UInt32) -> KeyAction? { bindings[DeviceConfig.key(usage)] }

    var parsedBindings: [(UInt32, KeyAction)] {
        bindings.compactMap { k, v in UInt32(k, radix: 16).map { ($0, v) } }.sorted { $0.0 < $1.0 }
    }
}

struct AppConfig: Codable, Equatable {
    var devices: [String: DeviceConfig] = [:]
    var compatibilityMode = false

    subscript(kind: DeviceKind) -> DeviceConfig {
        get { devices[kind.rawValue] ?? DeviceConfig() }
        set { devices[kind.rawValue] = newValue }
    }
}

enum ConfigStore {
    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PadLab", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("config.json")
    }

    static func load() -> AppConfig {
        guard let data = try? Data(contentsOf: url),
              let cfg = try? JSONDecoder().decode(AppConfig.self, from: data) else { return AppConfig() }
        return cfg
    }

    static func save(_ cfg: AppConfig) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(cfg) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - Routing plan

/// Splits the bindings into what macOS's own key remapper (hidutil) handles and what the
/// event tap handles. Plain key-to-key remaps go to hidutil; shortcuts and disabled keys go
/// to the tap. Modifier keys on the device are first turned into a private F13–F20 "slot".
struct RoutingPlan {
    var hidMaps: [DeviceKind: [(UInt32, UInt32)]] = [:]
    var deviceTap: [DeviceKind: [CGKeyCode: KeyAction]] = [:]
    var slotTap: [CGKeyCode: KeyAction] = [:]
    /// Scroll up / down / wheel click, per device (handled from mouse events).
    var pointerTap: [DeviceKind: [UInt32: KeyAction]] = [:]
    var warnings: [String] = []

    var needsTap: Bool {
        !slotTap.isEmpty || deviceTap.values.contains { !$0.isEmpty } || pointerTap.values.contains { !$0.isEmpty }
    }
    var usesSenderDetection: Bool {
        deviceTap.values.contains { !$0.isEmpty } || pointerTap.values.contains { !$0.isEmpty }
    }
    var tapKeyCodes: Set<CGKeyCode> { Set(deviceTap.values.flatMap { $0.keys }) }

    /// `tapOnly`: devices whose key table macOS refused; PadLab remaps their keys itself.
    static func build(_ cfg: AppConfig, tapOnly: Set<DeviceKind> = []) -> RoutingPlan {
        var plan = RoutingPlan()
        var freeSlots = KeyCatalog.slotUsages
        for kind in DeviceKind.allCases {
            let all = cfg[kind].parsedBindings
            let bindings = all.filter { !PseudoKey.all.contains($0.0) }
            plan.pointerTap[kind] = Dictionary(uniqueKeysWithValues: all.filter { PseudoKey.all.contains($0.0) })
            var maps: [(UInt32, UInt32)] = []
            var tap: [CGKeyCode: KeyAction] = [:]
            let simpleTargets = Set(bindings.filter { !$0.1.needsTap }.map { $0.1.target })

            if tapOnly.contains(kind) {
                // Everything goes through PadLab's event tap; macOS's key table isn't used.
                for (src, action) in bindings where action.needsTap || src != action.target {
                    if KeyCatalog.modifierUsages.contains(src) {
                        plan.warnings.append("\(kind.name): \(KeyCatalog.name(src)) can't be remapped, because macOS refused this device's key table.")
                    } else if let kc = KeyCatalog.keyCode(src) {
                        tap[kc] = action
                    }
                }
                plan.hidMaps[kind] = []
                plan.deviceTap[kind] = tap
                continue
            }

            for (src, action) in bindings where !action.needsTap && src != action.target {
                maps.append((src, action.target))
            }
            for (src, action) in bindings where action.needsTap {
                let needSlot = cfg.compatibilityMode
                    || KeyCatalog.modifierUsages.contains(src)
                    || simpleTargets.contains(src)
                    || KeyCatalog.keyCode(src) == nil
                if needSlot {
                    guard !freeSlots.isEmpty else {
                        plan.warnings.append("\(kind.name): no free slot for \(KeyCatalog.name(src)). Up to 8 keys can use slots.")
                        continue
                    }
                    let slot = freeSlots.removeFirst()
                    maps.append((src, slot))
                    if let kc = KeyCatalog.keyCode(slot) { plan.slotTap[kc] = action }
                } else if let kc = KeyCatalog.keyCode(src) {
                    tap[kc] = action
                }
            }
            plan.hidMaps[kind] = maps
            plan.deviceTap[kind] = tap
        }
        return plan
    }
}
