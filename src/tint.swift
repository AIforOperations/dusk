// Red mode and extra dimming through each display's gamma table.
// Windows are not redrawn (a colour profile change redraws them all and flashes), nothing is
// saved in the system, and macOS restores the normal colours by itself when Dusk quits.
import CoreGraphics

@MainActor
final class Tint {
    private struct Table { var r, g, b: [CGGammaValue] }
    private var base: [CGDirectDisplayID: Table] = [:]
    private var applied: [CGDirectDisplayID: Table] = [:]
    private(set) var red: RedLevel = .off
    /// Light left on external screens: 1 is normal. Never below 0.4, so a screen cannot go black.
    private(set) var light: Double = 1

    func set(red: RedLevel? = nil, light: Double? = nil) {
        let r = red ?? self.red, l = max(0.4, min(1, light ?? self.light))
        guard r != self.red || l != self.light || !intact else { return }
        if !intact { base = [:]; CGDisplayRestoreColorSyncSettings() }
        self.red = r
        self.light = l
        apply()
    }

    /// False when macOS replaced our tables, for example after a resolution or profile change.
    var intact: Bool {
        if red == .off && light == 1 { return true }
        return RedEngine.displays().allSatisfy { id in
            guard let want = applied[id], let now = read(id), now.r.count == want.r.count else { return false }
            return zip([now.r, now.g, now.b], [want.r, want.g, want.b]).allSatisfy {
                abs($0.last! - $1.last!) < 0.01 && abs($0[$0.count / 2] - $1[$1.count / 2]) < 0.01
            }
        }
    }

    /// After wake or a screen change macOS can drop the tables: read the normal ones and apply again.
    func reload() {
        base = [:]
        if red != .off || light < 1 { CGDisplayRestoreColorSyncSettings(); apply() }
    }

    private func apply() {
        if red == .off && light == 1 {
            CGDisplayRestoreColorSyncSettings()
            base = [:]
            applied = [:]
            return
        }
        for id in RedEngine.displays() {
            guard let t = base[id] ?? read(id) else { continue }
            base[id] = t
            let l = CGDisplayIsBuiltin(id) != 0 ? 1 : light
            let k = red.limits
            let r = t.r.map { $0 * Float(l) }
            let g = t.g.map { $0 * Float(l * k.green) }
            let b = t.b.map { $0 * Float(l * k.blue) }
            CGSetDisplayTransferByTable(id, UInt32(r.count), r, g, b)
            applied[id] = read(id)
        }
    }

    private func read(_ id: CGDirectDisplayID) -> Table? {
        var n: UInt32 = 0
        let cap = max(256, Int(CGDisplayGammaTableCapacity(id)))
        var r = [CGGammaValue](repeating: 0, count: cap), g = r, b = r
        guard CGGetDisplayTransferByTable(id, UInt32(cap), &r, &g, &b, &n) == .success, n > 1 else { return nil }
        let c = Int(n)
        return Table(r: Array(r[..<c]), g: Array(g[..<c]), b: Array(b[..<c]))
    }
}
