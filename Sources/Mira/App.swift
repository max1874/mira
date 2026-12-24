import AppKit
import Carbon.HIToolbox
import IOKit.pwr_mgt
import Observation
import ServiceManagement
import SwiftUI

/// Everything Mira does. Nothing runs while the panel is hidden, except the idle timer of
/// Display Off After 10s while that is on, and Sleep's two observers until the first sleep after it is over.
@Observable final class Mira {
    private static let quickOffKey = "quickDisplayOff"
    private static let quickOffDelay: TimeInterval = 10
    private static let bluetoothOffKey = "bluetoothOff"
    private static let agentHolds: Set = [
        "Google Chrome: Capturing", "chrome-headless-shell: Capturing", "SkyComputerUseService: Codex Computer Use interaction",
    ]

    let monitor = SystemMonitor()
    private(set) var quickOff = false
    private(set) var openAtLogin = false
    private var assertion: IOPMAssertionID?
    var keepAwake: Bool { assertion != nil }

    @ObservationIgnored private var idleTimer: Timer?
    @ObservationIgnored private var displayOffSent = false
    @ObservationIgnored private var sleepObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var awakeSince: Date?
    @ObservationIgnored private var stillTimer: Timer?
    @ObservationIgnored private var hotKey: EventHotKeyRef?
    @ObservationIgnored private lazy var panel = FloatingPanel(content: Panel(app: self)) { [unowned self] in monitor.stop() }

    init() {
        restoreBluetooth()
        if UserDefaults.standard.bool(forKey: Self.quickOffKey) { setQuickOff(true) }
        registerHotKey()
    }

    func toggle() {
        panel.isVisible ? panel.hide() : show()
    }

    func show() {
        stillTimer?.invalidate()
        openAtLogin = SMAppService.mainApp.status == .enabled // can also change in System Settings
        monitor.start()
        panel.present()
    }

    // Prevents idle system sleep only: the display still turns off on schedule.
    func setKeepAwake(_ on: Bool) {
        if let id = assertion, !on {
            IOPMAssertionRelease(id)
            assertion = nil
        } else if assertion == nil, on {
            var id = IOPMAssertionID(0)
            let type = kIOPMAssertionTypePreventUserIdleSystemSleep as CFString
            if IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Mira" as CFString, &id) == kIOReturnSuccess {
                assertion = id
            }
        }
    }

    // The system setting counts whole minutes and needs an admin password, so the 10 s timeout is ours;
    // turning it off leaves the system's own timeout, which was never changed.
    func setQuickOff(_ on: Bool) {
        quickOff = on
        UserDefaults.standard.set(on, forKey: Self.quickOffKey)
        idleTimer?.invalidate()
        idleTimer = nil
        if on { checkIdle() }
    }

    func setOpenAtLogin(_ on: Bool) {
        let app = SMAppService.mainApp
        try? on ? app.register() : app.unregister()
        openAtLogin = app.status == .enabled
    }

    func turnOffDisplay() {
        panel.hide()
        pmsetWhenStill("displaysleepnow")
    }

    // Sleep in the Apple menu leaves Bluetooth on, and on an M5 Mac it then wakes the closed Mac about once a minute.
    func sleep() {
        panel.hide()
        awakeSince = Date()
        if Bluetooth.isOn && sleepObservers.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            sleepObservers = [
                center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { _ in self.willSleep() },
                center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: nil) { _ in self.screensWoke() },
            ]
        }
        pmsetWhenStill("sleepnow")
    }

    func openActivityMonitor() {
        panel.hide()
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"), configuration: .init())
    }

    // Apple silicon has no public API for display sleep; pmset is what the system ships.
    private func pmset(_ command: String) {
        _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: [command])
    }

    // The key coming up, or the hand leaving the mouse, would light the screen again and cancel the sleep, so wait for
    // a second without input, ten at most. Summoning the panel again calls it off, and so does sleeping with the lid meanwhile.
    private func pmsetWhenStill(_ command: String, until deadline: Date = Date() + 10) {
        stillTimer?.invalidate()
        guard Date() < deadline else { return }
        guard idleTime < 1 else { return pmset(command) }
        stillTimer = .scheduledTimer(withTimeInterval: 1 - idleTime, repeats: false) { timer in
            if -timer.fireDate.timeIntervalSinceNow < 1 { self.pmsetWhenStill(command, until: deadline) }
        }
    }

    // Closing the lid or pulling the cable after Sleep wakes the Mac for a moment, and it must sleep again without
    // Bluetooth; once it has been awake for ten minutes, the next sleep is no longer this one.
    private func willSleep() {
        if let awakeSince, -awakeSince.timeIntervalSinceNow > 600 {
            sleepObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
            sleepObservers = []
            return
        }
        awakeSince = nil
        guard Bluetooth.isOn else { return }
        UserDefaults.standard.set(true, forKey: Self.bluetoothOffKey)
        Bluetooth.set(false)
    }

    private func screensWoke() {
        awakeSince = awakeSince ?? Date()
        restoreBluetooth()
    }

    // The mark is on disk, and stays until Bluetooth is really on, so a restart during sleep still brings it back.
    private func restoreBluetooth() {
        guard UserDefaults.standard.bool(forKey: Self.bluetoothOffKey) else { return }
        Bluetooth.set(true)
        if Bluetooth.isOn { UserDefaults.standard.removeObject(forKey: Self.bluetoothOffKey) }
    }

    private var idleTime: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }

    // Wakes when the idle time could first reach the delay, so an active user costs one wakeup per 10 s.
    private func checkIdle() {
        let idle = idleTime
        if idle < Self.quickOffDelay {
            displayOffSent = false
        } else if !displayOffSent && !displaySleepHeld() {
            pmset("displaysleepnow")
            displayOffSent = true
        }
        let next = idle < Self.quickOffDelay ? Self.quickOffDelay - idle : Self.quickOffDelay
        idleTimer = .scheduledTimer(withTimeInterval: next, repeats: false) { _ in self.checkIdle() }
        idleTimer?.tolerance = 0.5
    }

    // A playing video or a call holds the display awake; the system's own timeout honors that, so ours does too.
    // An agent's screenshots hold it the same way, for hours, with nobody watching: those do not count.
    private func displaySleepHeld() -> Bool {
        var byProcess: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&byProcess) == kIOReturnSuccess,
              let assertions = byProcess?.takeRetainedValue() as? [Int: [[String: Any]]] else { return false }
        return assertions.values.joined().contains { assertion in
            let text = { (key: String) in assertion[key] as? String ?? "" }
            return [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep].contains(text(kIOPMAssertionTypeKey))
                && assertion[kIOPMAssertionLevelKey] as? Int != Int(kIOPMAssertionLevelOff)
                && !Self.agentHolds.contains(text("Process Name") + ": " + text(kIOPMAssertionNameKey))
        }
    }

    // ⌃⇧⌘M from anywhere. A Carbon hot key needs no Accessibility permission and costs nothing until pressed.
    private func registerHotKey() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, app in
            Unmanaged<Mira>.fromOpaque(app!).takeUnretainedValue().toggle()
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil)
        let id = EventHotKeyID(signature: OSType(0x4D495241), id: 1) // "MIRA"
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | shiftKey | cmdKey), id, GetApplicationEventTarget(), 0, &hotKey)
    }
}

/// macOS has no public Bluetooth switch; these are the private functions blueutil uses. Without them Sleep only sleeps.
private enum Bluetooth {
    private static let framework = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)
    private static let getPower = dlsym(framework, "IOBluetoothPreferenceGetControllerPowerState")
        .map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self) }
    private static let setPower = dlsym(framework, "IOBluetoothPreferenceSetControllerPowerState")
        .map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Void).self) }

    static var isOn: Bool { getPower?() == 1 }

    // Returns once the switch has happened (2 s at most), so the Mac does not fall asleep before it.
    static func set(_ on: Bool) {
        guard let setPower else { return }
        setPower(on ? 1 : 0)
        for _ in 0..<20 {
            if isOn == on { return }
            usleep(100_000)
        }
    }
}

/// Floats over everything like Spotlight without activating Mira, so the app you were in keeps its menus.
/// Esc, a click elsewhere, or the hot key again puts it away.
final class FloatingPanel: NSPanel {
    private let onHide: () -> Void

    init(content: some View, onHide: @escaping () -> Void) {
        self.onHide = onHide
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentViewController = NSHostingController(rootView: content)
    }

    override var canBecomeKey: Bool { true }

    // Where Spotlight sits: centered, a fifth of the way down the screen under the pointer.
    func present() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.screens[0]
        let size = contentViewController!.view.fittingSize
        let area = screen.visibleFrame
        setFrame(NSRect(x: area.midX - size.width / 2, y: area.maxY - area.height / 5 - size.height, width: size.width, height: size.height), display: false)
        makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
        onHide()
    }

    override func resignKey() {
        super.resignKey()
        hide()
    }

    override func cancelOperation(_ sender: Any?) {
        hide()
    }
}
