import AppKit
import ApplicationServices
import Combine
import Foundation
import IOKit.hid
import ServiceManagement

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var config: AppConfig {
        didSet {
            guard config != oldValue else { return }
            ConfigStore.save(config)
            if config.devices.mapValues(\.bindings) != oldValue.devices.mapValues(\.bindings)
                || config.compatibilityMode != oldValue.compatibilityMode {
                applyKeys()
            }
        }
    }
    @Published var connected: Set<DeviceKind> = []
    @Published var lightingStatus: [DeviceKind: String] = [:]
    @Published var keyWarnings: [String] = []
    @Published var keyStatus = ""
    /// How each device's plain remaps are handled, for the Settings page.
    @Published var remapRoute: [DeviceKind: String] = [:]
    @Published var accessibilityOK = false
    @Published var inputMonitoringOK = false
    @Published var tapRunning = false
    @Published var lastKeyEvent: KeyEventInfo?
    @Published var detecting: DeviceKind?
    @Published var detectedKey: (DeviceKind, UInt32)?
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var diagnosticsOn = false {
        didSet { engine.monitorAll = diagnosticsOn; engine.update(plan) }
    }

    let hid = RazerHID()
    lazy var lighting = Lighting(hid: hid)
    let engine = KeyEngine()
    private var plan = RoutingPlan()
    private var pollTimer: Timer?
    private var lightingWork: [DeviceKind: DispatchWorkItem] = [:]

    var deviceDetectionAvailable: Bool { engine.senders.available }

    private init() {
        config = ConfigStore.load()
        hid.onDevicesChanged = { [weak self] in self?.devicesChanged() }
        hid.onKeyPressed = { [weak self] kind, usage in
            guard let self = self, self.detecting == kind else { return }
            self.detectedKey = (kind, usage)
            self.detecting = nil
        }
        engine.onEvent = { [weak self] info in self?.lastKeyEvent = info }
        refreshPermissions()
        connected = hid.connected
        applyKeys()
        for k in connected { applyLighting(k) }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    // MARK: Devices

    private func devicesChanged() {
        let now = hid.connected
        let added = now.subtracting(connected)
        connected = now
        engine.senders.refresh()
        guard !added.isEmpty else { return }
        // Give macOS a moment to finish setting the device up, then restore its settings.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self = self else { return }
            self.engine.senders.refresh()
            self.applyKeys()
            for k in added { self.applyLighting(k) }
        }
    }

    private func poll() {
        refreshPermissions()
        if hid.connected != connected { devicesChanged() }
    }

    // MARK: Permissions

    func refreshPermissions() {
        let ax = AXIsProcessTrusted()
        let im = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        if im && !inputMonitoringOK && !hid.canOpenDevices {
            hid.reopen()
            connected = hid.connected
        }
        let axChanged = ax != accessibilityOK
        accessibilityOK = ax
        inputMonitoringOK = im
        if axChanged && ax { engine.update(plan) }
        tapRunning = engine.isRunning
    }

    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        openSettings("Privacy_Accessibility")
    }

    func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        openSettings("Privacy_ListenEvent")
    }

    func openSettings(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            keyStatus = "Launch at login: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Keys

    func binding(_ kind: DeviceKind, _ usage: UInt32) -> KeyAction? { config[kind].binding(usage) }

    func setBinding(_ kind: DeviceKind, _ usage: UInt32, _ action: KeyAction?) {
        var dc = config[kind]
        dc.bindings[DeviceConfig.key(usage)] = action
        config[kind] = dc
    }

    func resetBindings(_ kind: DeviceKind) {
        var dc = config[kind]
        dc.bindings = [:]
        config[kind] = dc
    }

    var needsAccessibility: Bool { plan.needsTap && !accessibilityOK }

    func applyKeys() {
        plan = RoutingPlan.build(config)
        var refused: [DeviceKind: String] = [:]
        for kind in DeviceKind.allCases {
            let maps = plan.hidMaps[kind] ?? []
            if let err = HIDUtil.apply(kind, maps) {
                // Clearing an empty table can fail harmlessly; only a real table matters.
                if !maps.isEmpty { refused[kind] = err }
            }
        }
        if !refused.isEmpty {
            // macOS refused the key table for these devices: PadLab remaps their keys itself.
            plan = RoutingPlan.build(config, tapOnly: Set(refused.keys))
        }
        var problems = plan.warnings
        for kind in DeviceKind.allCases {
            if let err = refused[kind] {
                remapRoute[kind] = "Handled by PadLab (macOS key remapper refused: \(err))"
            } else {
                remapRoute[kind] = "Handled by macOS"
            }
        }
        engine.update(plan)
        tapRunning = engine.isRunning
        if plan.needsTap && !engine.isRunning {
            problems.append("Shortcuts and disabled keys need Accessibility permission. See Settings.")
        }
        if plan.usesSenderDetection && !engine.senders.available {
            if plan.pointerTap.values.contains(where: { !$0.isEmpty }) {
                problems.append("Scroll wheel actions need device detection, which this macOS version doesn't provide.")
            }
            if plan.deviceTap.values.contains(where: { !$0.isEmpty }) {
                problems.append("This macOS version doesn't report which device a key came from. Turn on Compatibility mode in Settings.")
            }
        }
        keyWarnings = problems
    }

    /// Puts every device back to its factory key layout (used when quitting).
    func clearKeyMappings() {
        for kind in DeviceKind.allCases { HIDUtil.apply(kind, []) }
        engine.stop()
    }

    // MARK: Lighting

    func setLighting(_ kind: DeviceKind, _ l: LightingConfig) {
        var dc = config[kind]
        dc.lighting = l
        config[kind] = dc
        // Debounce so dragging a colour picker doesn't flood the device.
        lightingWork[kind]?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.applyLighting(kind) }
        lightingWork[kind] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func applyLighting(_ kind: DeviceKind) {
        guard hid.connected.contains(kind) else {
            lightingStatus[kind] = "Not connected"
            return
        }
        lightingStatus[kind] = lighting.apply(kind, config[kind].lighting).text
    }

    func reapplyAll() {
        applyKeys()
        for k in connected { applyLighting(k) }
    }
}
