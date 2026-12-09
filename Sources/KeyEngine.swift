import AppKit
import CoreGraphics
import Foundation
import IOKit.hid

// MARK: - System key remapper (hidutil), per device

enum HIDUtil {
    private static func run(_ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = (String(data: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (p.terminationStatus, text)
    }

    /// Replaces the device's key mapping table. An empty list restores the defaults.
    /// Returns nil on success, or what hidutil reported.
    @discardableResult
    static func apply(_ kind: DeviceKind, _ pairs: [(UInt32, UInt32)]) -> String? {
        let base: UInt64 = 0x7_0000_0000
        let entries = pairs.map { src, dst in
            "{\"HIDKeyboardModifierMappingSrc\":\(base | UInt64(src)),\"HIDKeyboardModifierMappingDst\":\(base | UInt64(dst))}"
        }.joined(separator: ",")
        let set = "{\"UserKeyMapping\":[\(entries)]}"
        let ids = "\"VendorID\":\(DeviceKind.vendorID),\"ProductID\":\(kind.productID)"
        // First the whole device; if that is refused, only its keyboard part (usage page 1,
        // usage 6), since some devices also expose a mouse part that rejects a key table.
        let attempts = ["{\(ids)}", "{\(ids),\"PrimaryUsagePage\":1,\"PrimaryUsage\":6}"]
        var report = ""
        for m in attempts {
            let (code, text) = run(["property", "--matching", m, "--set", set])
            if code == 0 { return nil }
            report = "exit code \(code)" + (text.isEmpty ? " (no message)" : ": \(text.prefix(200))")
        }
        return report
    }
}

// MARK: - Which device sent a key? (private macOS functions, looked up at run time)

/// Each keyboard event carries the ID of the HID service that produced it. These functions
/// are not public API, so they are loaded with dlsym; if one is missing, device detection is
/// reported as unavailable and Compatibility mode can be used instead.
final class SenderLookup {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias CopyServices = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
    private typealias CopyProperty = @convention(c) (UnsafeRawPointer, CFString) -> UnsafeMutableRawPointer?
    private typealias GetRegistryID = @convention(c) (UnsafeRawPointer) -> UnsafeRawPointer?
    private typealias CopyHIDEvent = @convention(c) (UnsafeRawPointer) -> UnsafeMutableRawPointer?
    private typealias GetSenderID = @convention(c) (UnsafeMutableRawPointer) -> UInt64

    private let createClient: CreateClient?
    private let copyServices: CopyServices?
    private let copyProperty: CopyProperty?
    private let getRegistryID: GetRegistryID?
    private let copyHIDEvent: CopyHIDEvent?
    private let getSenderID: GetSenderID?
    private var client: UnsafeMutableRawPointer?

    private var map: [UInt64: DeviceKind] = [:]
    private var lastRefresh = Date.distantPast

    init() {
        let h = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        func sym<T>(_ name: String, _: T.Type) -> T? {
            guard let p = dlsym(h, name) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        createClient = sym("IOHIDEventSystemClientCreateSimpleClient", CreateClient.self)
        copyServices = sym("IOHIDEventSystemClientCopyServices", CopyServices.self)
        copyProperty = sym("IOHIDServiceClientCopyProperty", CopyProperty.self)
        getRegistryID = sym("IOHIDServiceClientGetRegistryID", GetRegistryID.self)
        copyHIDEvent = sym("CGEventCopyIOHIDEvent", CopyHIDEvent.self)
        getSenderID = sym("IOHIDEventGetSenderID", GetSenderID.self)
        client = createClient?(kCFAllocatorDefault)
        refresh()
    }

    var available: Bool {
        client != nil && copyServices != nil && copyProperty != nil && getRegistryID != nil
            && copyHIDEvent != nil && getSenderID != nil
    }

    func refresh() {
        lastRefresh = Date()
        guard let client = client, let copyServices = copyServices, let copyProperty = copyProperty,
              let getRegistryID = getRegistryID, let raw = copyServices(client) else { return }
        let services = Unmanaged<CFArray>.fromOpaque(raw).takeRetainedValue()
        var newMap: [UInt64: DeviceKind] = [:]
        for i in 0..<CFArrayGetCount(services) {
            guard let s = CFArrayGetValueAtIndex(services, i) else { continue }
            func num(_ key: String) -> Int? {
                guard let p = copyProperty(s, key as CFString) else { return nil }
                return (Unmanaged<AnyObject>.fromOpaque(p).takeRetainedValue() as? NSNumber)?.intValue
            }
            guard num("VendorID") == DeviceKind.vendorID, let pid = num("ProductID"),
                  let kind = DeviceKind.allCases.first(where: { $0.productID == pid }),
                  let idp = getRegistryID(s),
                  let id = (Unmanaged<AnyObject>.fromOpaque(idp).takeUnretainedValue() as? NSNumber)?.uint64Value
            else { continue }
            newMap[id] = kind
        }
        map = newMap
    }

    /// Returns (sender ID, device) for a keyboard event; device is nil for other keyboards.
    func sender(of event: CGEvent) -> (UInt64, DeviceKind?)? {
        guard let copyHIDEvent = copyHIDEvent, let getSenderID = getSenderID else { return nil }
        guard let ev = copyHIDEvent(Unmanaged.passUnretained(event).toOpaque()) else { return nil }
        let id = getSenderID(ev)
        Unmanaged<AnyObject>.fromOpaque(ev).release()
        if map[id] == nil, Date().timeIntervalSince(lastRefresh) > 0.5 { refresh() }
        return (id, map[id])
    }
}

// MARK: - Event tap: shortcuts and disabled keys

struct KeyEventInfo: Equatable {
    var keyName: String
    var sender: String
}

final class KeyEngine {
    private static let marker: Int64 = 0x5041_444C   // "PADL": events PadLab posts itself

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var plan = RoutingPlan()
    private var tapCodes: Set<CGKeyCode> = []
    private var held: [CGKeyCode: KeyAction] = [:]
    private var heldClick: KeyAction?
    let senders = SenderLookup()

    var onEvent: ((KeyEventInfo) -> Void)?
    var monitorAll = false   // diagnostics: report every key press

    var isRunning: Bool { tap != nil }

    func update(_ newPlan: RoutingPlan) {
        plan = newPlan
        tapCodes = newPlan.tapKeyCodes
        if plan.needsTap || monitorAll { start() } else { stop() }
    }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .keyUp, .scrollWheel, .otherMouseDown, .otherMouseUp]
        let mask = types.reduce(0) { $0 | (1 << $1.rawValue) }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                        callback: { _, type, event, ctx in
                                            let me = Unmanaged<KeyEngine>.fromOpaque(ctx!).takeUnretainedValue()
                                            return me.handle(type: type, event: event)
                                        }, userInfo: ctx) else { return false }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        guard let t = tap else { return }
        CGEvent.tapEnable(tap: t, enable: false)
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
        held.removeAll()
        heldClick = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == KeyEngine.marker {
            return Unmanaged.passUnretained(event)
        }
        switch type {
        case .scrollWheel: return handleScroll(event)
        case .otherMouseDown, .otherMouseUp: return handleClick(event, down: type == .otherMouseDown)
        default: break
        }
        let kc = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let down = type == .keyDown
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if monitorAll, down, !isRepeat { report(event, kc) }

        // Key release of something we already took over.
        if !down, let action = held.removeValue(forKey: kc) {
            post(action, down: false, isRepeat: false, base: event.flags)
            return nil
        }

        var action = plan.slotTap[kc]
        if action == nil, tapCodes.contains(kc),
           let found = senders.sender(of: event), let kind = found.1 {
            action = plan.deviceTap[kind]?[kc]
        }
        guard let act = action else { return Unmanaged.passUnretained(event) }

        if down {
            if !isRepeat { held[kc] = act }
            post(act, down: true, isRepeat: isRepeat, base: event.flags)
        }
        return nil
    }

    // MARK: Tartarus scroll wheel

    /// One key press per wheel notch. Only notched wheels are touched; trackpads and
    /// smooth-scrolling mice send "continuous" events and always pass straight through.
    private func handleScroll(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return pass }
        var delta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        if monitorAll, delta != 0 { report(event, name: "Scroll wheel") }
        guard plan.pointerTap.values.contains(where: { !$0.isEmpty }),
              let kind = senders.sender(of: event)?.1, let map = plan.pointerTap[kind] else { return pass }
        let hasScroll = map[PseudoKey.scrollUp] != nil || map[PseudoKey.scrollDown] != nil
        if delta == 0 { return hasScroll ? nil : pass }
        // With "natural scrolling" on, macOS flips the numbers; flip back to the real direction.
        if let ns = NSEvent(cgEvent: event), ns.isDirectionInvertedFromDevice { delta = -delta }
        guard let action = map[delta > 0 ? PseudoKey.scrollUp : PseudoKey.scrollDown] else {
            return pass
        }
        post(action, down: true, isRepeat: false, base: event.flags)
        post(action, down: false, isRepeat: false, base: event.flags)
        return nil
    }

    private func handleClick(_ event: CGEvent, down: Bool) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if !down, let a = heldClick {
            heldClick = nil
            post(a, down: false, isRepeat: false, base: event.flags)
            return nil
        }
        if monitorAll, down { report(event, name: "Mouse button \(event.getIntegerValueField(.mouseEventButtonNumber) + 1)") }
        guard plan.pointerTap.values.contains(where: { !$0.isEmpty }),
              let kind = senders.sender(of: event)?.1,
              let action = plan.pointerTap[kind]?[PseudoKey.wheelClick] else { return pass }
        if down {
            heldClick = action
            post(action, down: true, isRepeat: false, base: event.flags)
        }
        return nil
    }

    private func report(_ event: CGEvent, _ kc: CGKeyCode) {
        report(event, name: KeyCatalog.byKeyCode[kc]?.name ?? "code \(kc)")
    }

    private func report(_ event: CGEvent, name: String) {
        let who: String
        if let found = senders.sender(of: event) {
            who = found.1?.name ?? "another device (sender \(found.0))"
        } else {
            who = "unknown: device detection unavailable"
        }
        let info = KeyEventInfo(keyName: name, sender: who)
        DispatchQueue.main.async { self.onEvent?(info) }
    }

    /// Plays a shortcut: modifiers down, key down … key up, modifiers up.
    private func post(_ action: KeyAction, down: Bool, isRepeat: Bool, base: CGEventFlags) {
        guard action.kind == .key, let target = KeyCatalog.keyCode(action.target) else { return }
        let src = CGEventSource(stateID: .privateState)
        let keep = base.intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand])
        let mods = Mods.ordered.filter { action.mods.contains($0.0) }

        func send(_ e: CGEvent?) {
            guard let e = e else { return }
            e.setIntegerValueField(.eventSourceUserData, value: KeyEngine.marker)
            e.post(tap: .cghidEventTap)
        }
        func modEvent(_ code: CGKeyCode, _ flags: CGEventFlags, _ isDown: Bool) -> CGEvent? {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: isDown)
            e?.type = .flagsChanged
            e?.flags = flags
            return e
        }

        if down {
            var flags = keep
            if !isRepeat {
                for (_, code, flag, _) in mods {
                    flags.insert(flag)
                    send(modEvent(code, flags, true))
                }
            }
            let e = CGEvent(keyboardEventSource: src, virtualKey: target, keyDown: true)
            e?.flags = keep.union(action.mods.cgFlags)
            if isRepeat { e?.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
            send(e)
        } else {
            var flags = keep.union(action.mods.cgFlags)
            let e = CGEvent(keyboardEventSource: src, virtualKey: target, keyDown: false)
            e?.flags = flags
            send(e)
            for (_, code, flag, _) in mods.reversed() {
                flags.remove(flag)
                if keep.contains(flag) { continue }
                send(modEvent(code, flags, false))
            }
        }
    }
}
