import AppKit
import ServiceManagement
import SwiftUI

struct Preset: Codable, Equatable, Identifiable {
    var id: String
    var symbol: String
    var brightness: Int
    var contrast: Int
    var red: RedLevel
    var grey: Bool?  // missing in presets saved before grey mode

    static let defaults = [
        Preset(id: "Code", symbol: "chevron.left.forwardslash.chevron.right", brightness: 10, contrast: 70, red: .off),
        Preset(id: "Read", symbol: "text.alignleft", brightness: 8, contrast: 70, red: .off),
        Preset(id: "Video", symbol: "play.fill", brightness: 18, contrast: 70, red: .off),
        Preset(id: "Night", symbol: "moon.fill", brightness: 3, contrast: 60, red: .light),
    ]
}

@MainActor
final class Model: ObservableObject {
    @Published var presets: [Preset]
    @Published var active: String?
    @Published var brightness = 0
    @Published var contrast = 0
    @Published var red: RedLevel = .off
    @Published var grey = false
    @Published var connected = false     // values were read at least once and the monitor is not lost
    @Published var monitorName = "No external monitor"

    @Published var atLogin = SMAppService.mainApp.status == .enabled

    var onHotkeyChange: ((String, String) -> Void)?
    static let range = -50...100   // below 0: the monitor is at its lowest and the picture is dimmed
    private let tint = Tint()
    private let queue = DispatchQueue(label: "dusk.monitor", qos: .userInitiated)
    private var pending: [Control: Int] = [:]

    init() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "presets"), let p = try? JSONDecoder().decode([Preset].self, from: data), p.count == 4 {
            presets = p
        } else { presets = Preset.defaults }
        active = d.string(forKey: "active")
    }

    var activePreset: Preset? { presets.first { $0.id == active } }

    /// True when the sliders no longer match the chosen preset.
    var edited: Bool {
        guard connected, let p = activePreset else { return false }
        return p.brightness != brightness || p.contrast != contrast || p.red != red || (p.grey ?? false) != Grey.isOurs
    }

    /// Reads the real values. Runs at launch, when the panel opens and when a screen connects.
    func refresh() {
        Grey.forgetIfOff()
        grey = Grey.on
        let external = NSScreen.screens.first {
            let n = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return n.map { CGDisplayIsBuiltin($0) == 0 } ?? false
        }
        monitorName = external?.localizedName ?? "No external monitor"
        guard external != nil else { connected = false; stopRetry(); setLink(.none); return }
        if quietUntil > Date() { return later(quietUntil.timeIntervalSinceNow) }  // just woke: the hub is not ready
        guard busySince == nil else { watch(); return }  // a request is still running: never queue behind it
        run { () -> (Int?, Int?) in
            let b = Monitor.get(.brightness)
            return (b, b == nil ? nil : Monitor.get(.contrast))
        } done: { b, c in
            guard let b else { return self.retry == nil ? self.noAnswer() : () }
            self.readOnce = true
            self.answered()
            // a value the person already chose wins over the one just read
            if self.pending[.brightness] == nil, !(b == 0 && self.brightness < 0) { self.brightness = b; self.dim(b) }
            if self.pending[.contrast] == nil, let c { self.contrast = c }
            self.pump()
        }
    }

    // MARK: talking to the monitor

    /// ok: the monitor answers. waiting: trying again after 1, 2, 4, 8, 16 s. lost: says so and tries every 30 s.
    enum Link { case none, ok, waiting, lost }
    @Published var link = Link.waiting
    var onLinkChange: (() -> Void)?
    private var busySince: Date?            // a request is running on the queue
    @Published var readOnce = false         // the real values were read at least once
    var quietUntil = Date.distantPast       // no requests before this, set after wake
    private var attempt = 0
    private var retry: DispatchWorkItem?
    private static let backoff: [Double] = [1, 2, 4, 8, 16]
    private static let slow = 30.0, stuckAfter = 5.0

    /// Runs one request on the monitor queue, and notices when it does not come back.
    private func run<T>(_ work: @escaping () -> T, done: @escaping (T) -> Void) {
        let started = Date()
        busySince = started
        queue.async {
            let result = work()
            DispatchQueue.main.async {
                if self.busySince == started { self.busySince = nil }
                done(result)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.stuckAfter + 0.1) { self.watch() }
    }

    private func watch() {
        if let s = busySince, Date().timeIntervalSince(s) > Self.stuckAfter, retry == nil { noAnswer() }
    }

    private func setLink(_ l: Link) {
        guard l != link else { return }
        link = l
        onLinkChange?()
    }

    private func answered() {
        attempt = 0
        stopRetry()
        connected = true
        setLink(.ok)
    }

    /// No answer, or a request that does not return: try again later, faster at first.
    private func noAnswer() {
        let wait: Double
        if attempt < Self.backoff.count { wait = Self.backoff[attempt]; attempt += 1; setLink(.waiting) }
        else { wait = Self.slow; connected = false; setLink(.lost) }
        let w = DispatchWorkItem { [weak self] in self?.retry = nil; self?.refresh() }
        retry?.cancel()
        retry = w
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: w)
    }

    private func stopRetry() { retry?.cancel(); retry = nil }

    /// One more look after the given seconds, without counting it as a failed try.
    private func later(_ seconds: Double) {
        let w = DispatchWorkItem { [weak self] in self?.retry = nil; self?.refresh() }
        retry?.cancel()
        retry = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, seconds), execute: w)
    }

    /// Called once at launch: take over a red mode that redswitch set through colour profiles.
    func start() {
        Grey.forgetIfOff()
        if Grey.isOurs { Grey.switchOff() }
        let level = RedEngine.current
        RedEngine.apply(.off)
        // The system needs a moment to load the normal profiles; only then read the base tables.
        DispatchQueue.main.asyncAfter(deadline: .now() + (level == .off ? 0 : 0.6)) {
            if level != .off { self.setRed(level) }
            else if let p = self.activePreset, p.red != .off || p.brightness < 0 || p.grey == true { self.choose(p) }
            self.refresh()
        }
    }

    /// Colours return to normal when the app ends, so the saved state must say so.
    func stop() {
        RedEngine.save(.off)
        Grey.forgetIfOff()
        if Grey.isOurs { Grey.switchOff() }
    }

    /// After wake or when a screen was connected: a new start for the monitor.
    func screensChanged() {
        tint.reload()
        attempt = 0
        stopRetry()
        refresh()
    }

    /// Resolution, profile or HDR changed: put the tint back only if macOS removed it.
    func repairTint() { if !tint.intact { tint.reload() } }

    private func dim(_ b: Int) { tint.set(light: b < 0 ? 1 + 0.6 * Double(b) / 50 : 1) }

    func set(_ c: Control, _ value: Int) {
        let v = max(c == .brightness ? Self.range.lowerBound : 0, min(100, value))
        if c == .brightness {
            let was = max(0, brightness)
            brightness = v
            dim(v)
            if max(0, v) == was && v < 0 { return }  // the monitor is already at 0
        } else { contrast = v }
        pending[c] = max(0, v)
        pump()
    }

    /// Sends only the newest value, so a fast slider drag never builds a queue.
    /// While the monitor does not answer, the newest values wait here.
    private func pump() {
        guard link == .ok, busySince == nil, quietUntil <= Date(), !pending.isEmpty else { return }
        let batch = pending
        pending = [:]
        run { batch.map { Monitor.set($0.key, $0.value) }.allSatisfy { $0 } } done: { ok in
            if ok { self.pump() } else {
                for (c, v) in batch where self.pending[c] == nil { self.pending[c] = v }
                if self.retry == nil { self.noAnswer() }
            }
        }
    }

    func setRed(_ level: RedLevel) {
        tint.set(red: level)
        red = level
        RedEngine.save(level)
    }

    func setGrey(_ on: Bool) {
        if on { Grey.switchOn() } else { Grey.switchOff() }
        grey = Grey.on
    }

    func choose(_ p: Preset) {
        active = p.id
        UserDefaults.standard.set(p.id, forKey: "active")
        set(.brightness, p.brightness)
        set(.contrast, p.contrast)
        setRed(p.red)
        // A preset without grey ends only Dusk's own grey, not a filter the person set in macOS.
        if p.grey == true { setGrey(true) } else if Grey.isOurs { setGrey(false) }
    }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSLog("Dusk: open at login failed: \(error.localizedDescription)") }
        atLogin = SMAppService.mainApp.status == .enabled
    }

    func saveActive() {
        guard let i = presets.firstIndex(where: { $0.id == active }) else { return }
        presets[i].brightness = brightness
        presets[i].contrast = contrast
        presets[i].red = red
        presets[i].grey = Grey.isOurs
        UserDefaults.standard.set(try? JSONEncoder().encode(presets), forKey: "presets")
    }

    func hotkey(_ n: Int) {
        switch n {
        case 1...4:
            choose(presets[n - 1])
            onHotkeyChange?(presets[n - 1].symbol, presets[n - 1].id)
        case 5, 6:
            guard readOnce, connected || link == .waiting else { return }
            set(.brightness, brightness + (n == 5 ? -2 : 2))
            onHotkeyChange?("sun.max.fill", "\(brightness)")
        default: break
        }
    }
}
