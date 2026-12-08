import Foundation
import IOKit
import IOKit.hid

/// Builds Razer's 90-byte control report (layout from the openrazer project):
/// [0] status, [1] transaction id, [2-3] remaining packets, [4] protocol, [5] data size,
/// [6] command class, [7] command id, [8..87] arguments, [88] CRC (XOR of 2..87), [89] reserved.
enum RazerReport {
    static func make(tid: UInt8, cls: UInt8, cmd: UInt8, size: UInt8, args: [UInt8]) -> [UInt8] {
        var r = [UInt8](repeating: 0, count: 90)
        r[1] = tid
        r[5] = size
        r[6] = cls
        r[7] = cmd
        for (i, a) in args.prefix(80).enumerated() { r[8 + i] = a }
        var crc: UInt8 = 0
        for i in 2..<88 { crc ^= r[i] }
        r[88] = crc
        return r
    }
}

enum SendResult: Equatable {
    case ok
    case unverified
    case failed(String)

    var text: String {
        switch self {
        case .ok: return "Applied"
        case .unverified: return "Sent (device did not confirm)"
        case .failed(let why): return "Failed: \(why)"
        }
    }
}

/// Finds the Tartarus V2 and Naga Hex V2, talks to them, and reports key presses for "Detect key".
final class RazerHID {
    static let notPermitted = IOReturn(bitPattern: 0xE00002E2)   // kIOReturnNotPermitted
    private let manager: IOHIDManager
    private(set) var openResult: IOReturn = kIOReturnSuccess
    /// The HID interface that answered last time, per device.
    private var goodInterface: [DeviceKind: IOHIDDevice] = [:]

    var onDevicesChanged: (() -> Void)?
    var onKeyPressed: ((DeviceKind, UInt32) -> Void)?

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching = DeviceKind.allCases.map { kind -> [String: Any] in
            [kIOHIDVendorIDKey: DeviceKind.vendorID, kIOHIDProductIDKey: kind.productID]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, _ in
            guard let ctx = ctx else { return }
            let me = Unmanaged<RazerHID>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { me.onDevicesChanged?() }
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            let me = Unmanaged<RazerHID>.fromOpaque(ctx).takeUnretainedValue()
            for (k, d) in me.goodInterface where d == device { me.goodInterface[k] = nil }
            DispatchQueue.main.async { me.onDevicesChanged?() }
        }, ctx)
        IOHIDManagerRegisterInputValueCallback(manager, { ctx, _, _, value in
            guard let ctx = ctx else { return }
            let me = Unmanaged<RazerHID>.fromOpaque(ctx).takeUnretainedValue()
            me.handle(value: value)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        reopen()
    }

    /// (Re)opens the devices. Needs Input Monitoring permission on modern macOS.
    func reopen() {
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    var canOpenDevices: Bool { openResult == kIOReturnSuccess }

    private func allDevices() -> [IOHIDDevice] {
        guard let cf = IOHIDManagerCopyDevices(manager) else { return [] }
        return (cf as NSSet).allObjects.map { $0 as! IOHIDDevice }
    }

    private static func intProp(_ d: IOHIDDevice, _ key: String) -> Int {
        (IOHIDDeviceGetProperty(d, key as CFString) as? NSNumber)?.intValue ?? 0
    }

    static func kind(of device: IOHIDDevice) -> DeviceKind? {
        let pid = intProp(device, kIOHIDProductIDKey)
        return DeviceKind.allCases.first { $0.productID == pid }
    }

    /// The USB interface number behind a HID device, read from the IOKit registry.
    static func interfaceNumber(_ d: IOHIDDevice) -> Int? {
        let service = IOHIDDeviceGetService(d)
        guard service != 0,
              let v = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "bInterfaceNumber" as CFString,
                                                      kCFAllocatorDefault,
                                                      IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        else { return nil }
        return (v as? NSNumber)?.intValue
    }

    /// Every HID interface of one device, best candidates for control reports first.
    func interfaces(_ kind: DeviceKind) -> [IOHIDDevice] {
        allDevices()
            .filter { RazerHID.kind(of: $0) == kind }
            .sorted { a, b in
                let pa = RazerHID.interfaceNumber(a) == kind.controlInterface
                let pb = RazerHID.interfaceNumber(b) == kind.controlInterface
                if pa != pb { return pa }
                let fa = RazerHID.intProp(a, kIOHIDMaxFeatureReportSizeKey)
                let fb = RazerHID.intProp(b, kIOHIDMaxFeatureReportSizeKey)
                if (fa >= 90) != (fb >= 90) { return fa >= 90 }
                return RazerHID.intProp(a, kIOHIDLocationIDKey) < RazerHID.intProp(b, kIOHIDLocationIDKey)
            }
    }

    var connected: Set<DeviceKind> { Set(allDevices().compactMap { RazerHID.kind(of: $0) }) }

    func interfaceSummary(_ kind: DeviceKind) -> String {
        let list = interfaces(kind)
        if list.isEmpty { return "Not connected" }
        let withFeature = list.filter { RazerHID.intProp($0, kIOHIDMaxFeatureReportSizeKey) >= 90 }.count
        let good: String
        if let g = goodInterface[kind] {
            good = "control interface \(RazerHID.interfaceNumber(g).map(String.init) ?? "?") confirmed"
        } else {
            good = "control interface not confirmed yet"
        }
        return "\(list.count) HID interfaces, \(withFeature) with control reports; \(good)"
    }

    // MARK: Sending

    /// Sends one report and checks the device's reply. Tries each interface until one answers.
    @discardableResult
    func send(_ kind: DeviceKind, _ report: [UInt8]) -> SendResult {
        var candidates = interfaces(kind)
        if candidates.isEmpty { return .failed("\(kind.name) is not connected") }
        if let good = goodInterface[kind] {
            candidates.removeAll { $0 == good }
            candidates.insert(good, at: 0)
        }
        var anySent = false
        var lastError = "no interface accepted the report"
        for dev in candidates {
            var out = report
            let r = IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, &out, out.count)
            guard r == kIOReturnSuccess else {
                lastError = r == RazerHID.notPermitted
                    ? "macOS blocked access. Allow PadLab under Input Monitoring."
                    : String(format: "error 0x%08X", UInt32(bitPattern: r))
                continue
            }
            anySent = true
            usleep(1000)
            var resp = [UInt8](repeating: 0, count: 90)
            var len = CFIndex(resp.count)
            let g = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &resp, &len)
            if g == kIOReturnSuccess, len >= 8, resp[6] == report[6], resp[7] == report[7] {
                goodInterface[kind] = dev
                switch resp[0] {
                case 0x02, 0x01: return .ok
                case 0x05: return .failed("the device does not support this command")
                default: return .unverified
                }
            }
        }
        return anySent ? .unverified : .failed(lastError)
    }

    /// Fire-and-forget send for animation frames (no reply check).
    func sendFast(_ kind: DeviceKind, _ report: [UInt8]) {
        guard let dev = goodInterface[kind] ?? interfaces(kind).first else { return }
        var out = report
        _ = IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, &out, out.count)
    }

    // MARK: Key detection

    private func handle(value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == UInt32(kHIDPage_KeyboardOrKeypad) else { return }
        let usage = IOHIDElementGetUsage(element)
        guard usage >= 0x04, usage <= 0xE7, IOHIDValueGetIntegerValue(value) == 1 else { return }
        let device = IOHIDElementGetDevice(element)
        guard let kind = RazerHID.kind(of: device) else { return }
        DispatchQueue.main.async { self.onKeyPressed?(kind, usage) }
    }
}
