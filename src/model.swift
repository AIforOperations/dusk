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
    @Published var connected = false
    @Published var monitorName = "No external monitor"

    @Published var atLogin = SMAppService.mainApp.status == .enabled

    var onHotkeyChange: ((String, String) -> Void)?
    static let range = -50...100   // below 0: the monitor is at its lowest and the picture is dimmed
    private let tint = Tint()
    private let queue = DispatchQueue(label: "dusk.monitor", qos: .userInitiated)
    private var pending: [Control: Int] = [:]
    private var sending = false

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
        monitorName = NSScreen.screens.first {
            let n = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return n.map { CGDisplayIsBuiltin($0) == 0 } ?? false
        }?.localizedName ?? "No external monitor"
        queue.async {
            let b = Monitor.get(.brightness)
            let c = b == nil ? nil : Monitor.get(.contrast)
            DispatchQueue.main.async {
                self.connected = b != nil
                guard self.pending.isEmpty, !self.sending else { return }
                if let b, !(b == 0 && self.brightness < 0) { self.brightness = b; self.dim(b) }
                if let c { self.contrast = c }
            }
        }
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

    /// After wake or when a screen was connected.
    func screensChanged() {
        tint.reload()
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
    private func pump() {
        guard !sending, !pending.isEmpty else { return }
        sending = true
        let batch = pending
        pending = [:]
        queue.async {
            for (c, v) in batch { Monitor.set(c, v) }
            DispatchQueue.main.async {
                self.sending = false
                self.pump()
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
            guard connected else { return }
            set(.brightness, brightness + (n == 5 ? -2 : 2))
            onHotkeyChange?("sun.max.fill", "\(brightness)")
        default: break
        }
    }
}
