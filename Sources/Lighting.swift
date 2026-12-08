import Foundation

// Lighting commands for both devices. Command classes, IDs, argument layouts, LED IDs and
// transaction IDs are ported from the openrazer project (GPL-2.0-or-later):
//   driver/razerchromacommon.c, driver/razerkbd_driver.c, driver/razermouse_driver.c
final class Lighting {
    private let hid: RazerHID

    // LED IDs (openrazer driver/razercommon.h)
    private static let ZERO_LED: UInt8 = 0x00
    private static let SCROLL_WHEEL_LED: UInt8 = 0x01
    private static let LOGO_LED: UInt8 = 0x04
    private static let BACKLIGHT_LED: UInt8 = 0x05
    private static let VARSTORE: UInt8 = 0x01   // the device remembers the setting

    /// Naga Hex V2 zones, in the order shown in the app.
    static let hexZoneLEDs: [UInt8] = [LOGO_LED, SCROLL_WHEEL_LED, BACKLIGHT_LED]

    init(hid: RazerHID) { self.hid = hid }

    func apply(_ kind: DeviceKind, _ cfg: LightingConfig) -> SendResult {
        switch kind {
        case .tartarusV2: return applyTartarus(cfg)
        case .nagaHexV2: return applyHex(cfg)
        }
    }

    private static func level(_ b: Double) -> UInt8 { UInt8(max(0, min(255, (b * 255).rounded()))) }

    // MARK: Tartarus V2 ("extended matrix" effects on BACKLIGHT_LED, transaction 0x1F)

    private func applyTartarus(_ c: LightingConfig) -> SendResult {
        let t = DeviceKind.tartarusV2
        func effect(_ size: UInt8, _ args: [UInt8], tid: UInt8 = 0x1F) -> [UInt8] {
            RazerReport.make(tid: tid, cls: 0x0F, cmd: 0x02, size: size,
                             args: [Lighting.VARSTORE, Lighting.BACKLIGHT_LED] + args)
        }
        let a = c.color, b = c.secondColor
        var result: SendResult
        switch c.effect {
        case .off:
            result = hid.send(t, effect(0x06, [0x00]))
        case .staticColor:
            result = hid.send(t, effect(0x09, [0x01, 0x00, 0x00, 0x01, a.r, a.g, a.b]))
        case .breathing:
            let (size, args): (UInt8, [UInt8])
            switch c.breathMode {
            case 0: (size, args) = (0x06, [0x02])
            case 2: (size, args) = (0x0C, [0x02, 0x02, 0x00, 0x02, a.r, a.g, a.b, b.r, b.g, b.b])
            default: (size, args) = (0x09, [0x02, 0x01, 0x00, 0x01, a.r, a.g, a.b])
            }
            // openrazer sends breathing to the Tartarus V2 twice: first with 0x3F, then 0x1F.
            _ = hid.send(t, effect(size, args, tid: 0x3F))
            result = hid.send(t, effect(size, args))
        case .spectrum:
            result = hid.send(t, effect(0x06, [0x03]))
        case .wave:
            result = hid.send(t, effect(0x06, [0x04, UInt8(max(1, min(2, c.waveDirection))), 0x28]))
        case .reactive:
            result = hid.send(t, effect(0x09, [0x05, 0x00, UInt8(max(1, min(4, c.reactiveSpeed))), 0x01, a.r, a.g, a.b]))
        }
        if case .failed = result { return result }
        // Brightness on the Tartarus V2 uses ZERO_LED, not BACKLIGHT_LED.
        let bright = RazerReport.make(tid: 0x1F, cls: 0x0F, cmd: 0x04, size: 0x03,
                                      args: [Lighting.VARSTORE, Lighting.ZERO_LED, Lighting.level(c.brightness)])
        _ = hid.send(t, bright)
        return result
    }

    // MARK: Naga Hex V2 (per-zone "mouse extended matrix" effects, transaction 0x3F)

    private func applyHex(_ c: LightingConfig) -> SendResult {
        let k = DeviceKind.nagaHexV2
        var first: SendResult?
        for (i, led) in Lighting.hexZoneLEDs.enumerated() {
            let col = c.linkZones ? (c.zoneColors.first ?? c.color) : c.zoneColors[i]
            let b = c.secondColor
            func effect(_ size: UInt8, _ args: [UInt8]) -> [UInt8] {
                RazerReport.make(tid: 0x3F, cls: 0x03, cmd: 0x0D, size: size,
                                 args: [Lighting.VARSTORE, led] + args)
            }
            let report: [UInt8]
            switch c.effect {
            case .off: report = effect(0x03, [0x00])
            case .staticColor: report = effect(0x06, [0x06, col.r, col.g, col.b])
            case .spectrum: report = effect(0x03, [0x04])
            case .reactive: report = effect(0x07, [0x02, UInt8(max(1, min(4, c.reactiveSpeed))), col.r, col.g, col.b])
            case .breathing:
                switch c.breathMode {
                case 0: report = effect(0x0A, [0x03, 0x03])
                case 2: report = effect(0x0A, [0x03, 0x02, col.r, col.g, col.b, b.r, b.g, b.b])
                default: report = effect(0x0A, [0x03, 0x01, col.r, col.g, col.b])
                }
            case .wave: report = effect(0x03, [0x04])   // not on this mouse; falls back to spectrum
            }
            let r = hid.send(k, report)
            if first == nil { first = r }
            let bright = RazerReport.make(tid: 0x3F, cls: 0x03, cmd: 0x03, size: 0x03,
                                          args: [Lighting.VARSTORE, led, Lighting.level(c.brightness)])
            _ = hid.send(k, bright)
        }
        return first ?? .failed("no zones")
    }

    func stopAnimations() {}
}
