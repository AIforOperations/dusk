// Dusk: work modes for an external monitor. Runs hidden, opens from Spotlight.
// No timers and no permissions: Carbon hotkeys, DDC on demand, wake and screen-change notifications.
// The panel never takes the keyboard, so the app in use keeps its focus.
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Accepts the first click although the panel is not the active window.
private final class ClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class App: NSObject, NSApplicationDelegate {
    let model = Model()
    private var panel: NSPanel?
    private var outside: Any?
    private var escape: EventHotKeyRef?
    private var toast: NSPanel?
    private var hide: DispatchWorkItem?
    private var addedPending = false
    private var settle: DispatchWorkItem?
    private var openedAt = Date.distantPast
    private var screens: Set<CGDirectDisplayID> = []

    func applicationDidFinishLaunching(_ n: Notification) {
        model.onHotkeyChange = { [weak self] in self?.show(symbol: $0, text: $1) }
        model.onLinkChange = { [weak self] in self?.fit() }
        screens = Set(RedEngine.displays())
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
            name: NSWorkspace.screensDidWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(otherApp(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(redMessage(_:)),
            name: RedEngine.message, object: nil, suspensionBehavior: .deliverImmediately)
        registerHotkeys()
        model.start()
        // Opened at login: stay hidden. Opened by hand: show the panel.
        let e = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = e?.eventID == kAEOpenApplication
            && e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin { openPanel() }
    }

    /// Dusk already runs and the person opens it again, for example from Spotlight.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel()
        return false
    }

    func applicationWillTerminate(_ n: Notification) { model.stop() }

    @objc private func redMessage(_ n: Notification) {
        if let s = n.object as? String, let level = RedLevel(rawValue: s) { model.setRed(level) }
    }

    /// The person switched apps by keyboard: close the panel.
    /// The first second is ignored, because Spotlight hands over to the last app then.
    @objc private func otherApp(_ n: Notification) {
        let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if a?.processIdentifier != getpid(), Date().timeIntervalSince(openedAt) > 1 { closePanel() }
    }

    @objc private func woke() {
        // the monitor and the hub need a few seconds after wake before they answer
        model.quietUntil = Date().addingTimeInterval(5)
        model.screensChanged()
    }

    private func openPanel() {
        openedAt = Date()
        model.refresh()
        let p = panel ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = true
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            p.contentView = ClickView(rootView: Panel(m: model, close: { [weak self] in self?.closePanel() }))
            panel = p
            return p
        }()
        let size = p.contentView?.fittingSize ?? .zero
        if p.frame.width >= 1, abs(p.frame.height - size.height) > 0.5 {  // keep the top edge, take the new height
            p.setFrame(NSRect(x: p.frame.minX, y: p.frame.maxY - size.height, width: size.width, height: size.height), display: false)
        }
        let s = mouseScreen()
        // Stay where the person put it, unless the pointer is on another screen.
        if p.frame.width < 1 || !s.contains(NSPoint(x: p.frame.midX, y: p.frame.midY)) {
            p.setFrame(NSRect(x: s.midX - size.width / 2, y: s.minY + s.height * 0.72 - size.height / 2,
                              width: size.width, height: size.height), display: true)
        }
        p.orderFrontRegardless()
        p.invalidateShadow()
        if outside == nil {  // a click in any other app closes the panel
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.closePanel() }
            }
        }
        if escape == nil {  // Escape belongs to Dusk only while the panel is open
            RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x4455_534B, id: 99),
                                GetApplicationEventTarget(), 0, &escape)
        }
    }

    /// The panel grows and shrinks with its content and keeps its top edge.
    private func fit() {
        guard let p = panel, p.isVisible else { return }
        DispatchQueue.main.async {
            let h = p.contentView?.fittingSize.height ?? p.frame.height
            guard abs(h - p.frame.height) > 0.5 else { return }
            p.setFrame(NSRect(x: p.frame.minX, y: p.frame.maxY - h, width: p.frame.width, height: h), display: true)
            p.invalidateShadow()
        }
    }

    func closePanel() {
        panel?.orderOut(nil)
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        if let e = escape { UnregisterEventHotKey(e); escape = nil }
    }

    private func mouseScreen() -> NSRect {
        let mouse = NSEvent.mouseLocation
        return (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.frame ?? .zero
    }

    /// Fires for resolution and profile changes too. Waits until the changes stop.
    @objc private func screensChanged() {
        let now = Set(RedEngine.displays())
        if now != screens { addedPending = true }
        let added = addedPending
        screens = now
        settle?.cancel()
        let w = DispatchWorkItem { [weak self] in
            self?.addedPending = false
            if added { self?.model.screensChanged() } else { self?.model.repairTint() }
        }
        settle = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (added ? 4 : 0.7), execute: w)
    }

    private func registerHotkeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = Int(id.id)
            MainActor.assumeIsolated {
                let app = NSApp.delegate as? App
                if n == 99 { app?.closePanel() } else { app?.model.hotkey(n) }
            }
            return noErr
        }, 1, &spec, nil, nil)
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_Minus, kVK_ANSI_Equal]
        for (i, key) in keys.enumerated() {
            var ref: EventHotKeyRef?
            let st = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey),
                EventHotKeyID(signature: 0x4455_534B, id: UInt32(i + 1)), GetApplicationEventTarget(), 0, &ref)
            if st != noErr { NSLog("Dusk: hotkey \(i + 1) is in use (\(st))") }
        }
    }

    private func show(symbol: String, text: String) {
        let host = NSHostingView(rootView: Toast(symbol: symbol, text: text))
        let size = host.fittingSize
        let p = toast ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.level = .statusBar
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            toast = p
            return p
        }()
        p.contentView = host
        let s = mouseScreen()
        p.setFrame(NSRect(x: s.midX - size.width / 2, y: s.minY + 110, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        hide?.cancel()
        let w = DispatchWorkItem { [weak p] in p?.orderOut(nil) }
        hide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: w)
    }
}

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if args.count >= 3, args[1] == "--render" {  // offscreen picture of the panel, for checks
        let m = Model()
        m.active = "Code"; m.brightness = 10; m.contrast = 70; m.connected = true; m.readOnce = true; m.link = .ok; m.monitorName = "Example monitor"
        if args.contains("lost") { m.connected = false; m.link = .lost }
        if args.contains("edited") { m.brightness = 24; m.red = .light; m.grey = true }
        let scheme: ColorScheme = args.contains("light") ? .light : .dark
        let r = ImageRenderer(content: Panel(m: m)
            .background(scheme == .dark ? Color(white: 0.13) : Color(white: 0.96)).environment(\.colorScheme, scheme))
        r.scale = 2
        if let t = r.nsImage?.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: args[2]))
        }
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
