import AppKit
import CoreGraphics
import Foundation

/// One key: its USB HID usage (keyboard page 0x07) and the matching macOS virtual key code.
struct KeyDef: Hashable, Identifiable {
    let usage: UInt32
    let keyCode: CGKeyCode
    let name: String
    let group: String
    var id: UInt32 { usage }
}

enum KeyCatalog {
    static let groups = ["Letters", "Numbers", "Editing", "Symbols", "Arrows & Navigation",
                         "Function Keys", "Keypad", "Modifiers"]

    static let all: [KeyDef] = {
        var k: [KeyDef] = []
        func add(_ u: UInt32, _ kc: CGKeyCode, _ n: String, _ g: String) {
            k.append(KeyDef(usage: u, keyCode: kc, name: n, group: g))
        }
        let letters: [(String, CGKeyCode)] = [
            ("A", 0x00), ("B", 0x0B), ("C", 0x08), ("D", 0x02), ("E", 0x0E), ("F", 0x03), ("G", 0x05),
            ("H", 0x04), ("I", 0x22), ("J", 0x26), ("K", 0x28), ("L", 0x25), ("M", 0x2E), ("N", 0x2D),
            ("O", 0x1F), ("P", 0x23), ("Q", 0x0C), ("R", 0x0F), ("S", 0x01), ("T", 0x11), ("U", 0x20),
            ("V", 0x09), ("W", 0x0D), ("X", 0x07), ("Y", 0x10), ("Z", 0x06),
        ]
        for (i, (n, kc)) in letters.enumerated() { add(0x04 + UInt32(i), kc, n, "Letters") }

        let digits: [(String, CGKeyCode)] = [
            ("1", 0x12), ("2", 0x13), ("3", 0x14), ("4", 0x15), ("5", 0x17),
            ("6", 0x16), ("7", 0x1A), ("8", 0x1C), ("9", 0x19), ("0", 0x1D),
        ]
        for (i, (n, kc)) in digits.enumerated() { add(0x1E + UInt32(i), kc, n, "Numbers") }

        add(0x28, 0x24, "Return", "Editing")
        add(0x29, 0x35, "Escape", "Editing")
        add(0x2A, 0x33, "Delete", "Editing")
        add(0x2B, 0x30, "Tab", "Editing")
        add(0x2C, 0x31, "Space", "Editing")
        add(0x4C, 0x75, "Forward Delete", "Editing")

        add(0x2D, 0x1B, "-", "Symbols"); add(0x2E, 0x18, "=", "Symbols")
        add(0x2F, 0x21, "[", "Symbols"); add(0x30, 0x1E, "]", "Symbols")
        add(0x31, 0x2A, "\\", "Symbols"); add(0x33, 0x29, ";", "Symbols")
        add(0x34, 0x27, "'", "Symbols"); add(0x35, 0x32, "`", "Symbols")
        add(0x36, 0x2B, ",", "Symbols"); add(0x37, 0x2F, ".", "Symbols")
        add(0x38, 0x2C, "/", "Symbols")

        add(0x52, 0x7E, "Up", "Arrows & Navigation")
        add(0x51, 0x7D, "Down", "Arrows & Navigation")
        add(0x50, 0x7B, "Left", "Arrows & Navigation")
        add(0x4F, 0x7C, "Right", "Arrows & Navigation")
        add(0x4A, 0x73, "Home", "Arrows & Navigation")
        add(0x4D, 0x77, "End", "Arrows & Navigation")
        add(0x4B, 0x74, "Page Up", "Arrows & Navigation")
        add(0x4E, 0x79, "Page Down", "Arrows & Navigation")

        let fCodes: [CGKeyCode] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
        for (i, kc) in fCodes.enumerated() { add(0x3A + UInt32(i), kc, "F\(i + 1)", "Function Keys") }
        let f13: [CGKeyCode] = [0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A]
        for (i, kc) in f13.enumerated() { add(0x68 + UInt32(i), kc, "F\(i + 13)", "Function Keys") }

        add(0x53, 0x47, "Keypad Clear", "Keypad")
        add(0x54, 0x4B, "Keypad /", "Keypad"); add(0x55, 0x43, "Keypad *", "Keypad")
        add(0x56, 0x4E, "Keypad -", "Keypad"); add(0x57, 0x45, "Keypad +", "Keypad")
        add(0x58, 0x4C, "Keypad Enter", "Keypad")
        let kp: [CGKeyCode] = [0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5B, 0x5C]
        for (i, kc) in kp.enumerated() { add(0x59 + UInt32(i), kc, "Keypad \(i + 1)", "Keypad") }
        add(0x62, 0x52, "Keypad 0", "Keypad"); add(0x63, 0x41, "Keypad .", "Keypad")
        add(0x67, 0x51, "Keypad =", "Keypad")

        add(0x39, 0x39, "Caps Lock", "Modifiers")
        add(0xE0, 0x3B, "Control", "Modifiers"); add(0xE1, 0x38, "Shift", "Modifiers")
        add(0xE2, 0x3A, "Option", "Modifiers"); add(0xE3, 0x37, "Command", "Modifiers")
        add(0xE4, 0x3E, "Right Control", "Modifiers"); add(0xE5, 0x3C, "Right Shift", "Modifiers")
        add(0xE6, 0x3D, "Right Option", "Modifiers"); add(0xE7, 0x36, "Right Command", "Modifiers")
        return k
    }()

    static let byUsage: [UInt32: KeyDef] = Dictionary(all.map { ($0.usage, $0) }, uniquingKeysWith: { a, _ in a })
    static let byKeyCode: [CGKeyCode: KeyDef] = Dictionary(all.map { ($0.keyCode, $0) }, uniquingKeysWith: { a, _ in a })

    /// Keys that macOS treats as modifiers (they arrive as flag changes, not key presses).
    static let modifierUsages: Set<UInt32> = [0x39, 0xE0, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7]

    /// F13–F20: almost no Mac keyboard has them, so they are used as private "slots".
    static let slotUsages: [UInt32] = Array(0x68...0x6F)

    static func name(_ usage: UInt32) -> String {
        switch usage {
        case PseudoKey.scrollUp: return "Scroll up"
        case PseudoKey.scrollDown: return "Scroll down"
        case PseudoKey.wheelClick: return "Wheel click"
        default: return byUsage[usage]?.name ?? String(format: "Key 0x%02X", usage)
        }
    }
    static func keyCode(_ usage: UInt32) -> CGKeyCode? { byUsage[usage]?.keyCode }
}

/// The Tartarus scroll wheel is a tiny mouse, not keys. These IDs stand for its actions.
enum PseudoKey {
    static let scrollUp: UInt32 = 0x1001
    static let scrollDown: UInt32 = 0x1002
    static let wheelClick: UInt32 = 0x1003
    static let all: Set<UInt32> = [scrollUp, scrollDown, wheelClick]

    /// What a wheel action sends when you first switch it to "Key / shortcut".
    static func defaultTarget(for source: UInt32) -> UInt32 {
        switch source {
        case scrollUp: return 0x52      // Up arrow
        case scrollDown: return 0x51    // Down arrow
        case wheelClick: return 0x2C    // Space
        default: return KeyCatalog.byUsage[source] != nil ? source : 0x04
        }
    }
}

/// Modifier keys that can be added to a shortcut.
struct Mods: OptionSet, Codable, Hashable {
    let rawValue: Int
    static let control = Mods(rawValue: 1)
    static let option = Mods(rawValue: 2)
    static let shift = Mods(rawValue: 4)
    static let command = Mods(rawValue: 8)

    /// In press order, with the macOS key code and event flag of each.
    static let ordered: [(Mods, CGKeyCode, CGEventFlags, String)] = [
        (.control, 0x3B, .maskControl, "⌃"),
        (.option, 0x3A, .maskAlternate, "⌥"),
        (.shift, 0x38, .maskShift, "⇧"),
        (.command, 0x37, .maskCommand, "⌘"),
    ]

    var cgFlags: CGEventFlags {
        var f: CGEventFlags = []
        for (m, _, flag, _) in Mods.ordered where contains(m) { f.insert(flag) }
        return f
    }

    var symbols: String { Mods.ordered.filter { contains($0.0) }.map { $0.3 }.joined() }

    init(rawValue: Int) { self.rawValue = rawValue }

    init(_ flags: NSEvent.ModifierFlags) {
        var m: Mods = []
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.command) { m.insert(.command) }
        self = m
    }
}
