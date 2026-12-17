// Brightness and contrast of external monitors over DDC/CI.
// Every call here blocks for 50 to 300 ms, so the app calls it on one background queue.
import Foundation
import IOKit

enum Control: UInt8 { case brightness = 0x10, contrast = 0x12 }

enum Monitor {
    /// Highest raw value per monitor and control, usually 100. Used only on the app's queue.
    nonisolated(unsafe) private static var top: [String: Int] = [:]
    private static func key(_ monitor: Int, _ c: Control) -> String { "\(monitor):\(c.rawValue)" }

    private static func services() -> [CFTypeRef] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(it) }
        var out: [CFTypeRef] = []
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            let place = IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String
            if place == "External", let av = IOAVServiceCreateWithService(nil, s) { out.append(av) }
        }
        return out
    }

    private static func send(_ payload: [UInt8], to s: CFTypeRef) -> Bool {
        var p = payload
        p.append(p.reduce(0x6E ^ 0x51, ^))
        return IOAVServiceWriteI2C(s, 0x37, 0x51, &p, UInt32(p.count)) == KERN_SUCCESS
    }

    private static func read(_ c: Control, from s: CFTypeRef, _ monitor: Int) -> Int? {
        for _ in 0..<4 {
            guard send([0x82, 0x01, c.rawValue], to: s) else { usleep(40_000); continue }
            usleep(50_000)
            var r = [UInt8](repeating: 0, count: 11)
            let ok = IOAVServiceReadI2C(s, 0x37, 0x51, &r, 11) == KERN_SUCCESS
            usleep(40_000)
            if ok, r[2] == 0x02, r[3] == 0, r[4] == c.rawValue, r[0..<10].reduce(0x50, ^) == r[10] {
                let max = Int(r[6]) << 8 | Int(r[7]), now = Int(r[8]) << 8 | Int(r[9])
                guard max > 0 else { return nil }
                top[key(monitor, c)] = max
                return min(100, (now * 100 + max / 2) / max)
            }
        }
        return nil
    }

    /// Value from the first monitor that answers, or nil when none does.
    static func get(_ c: Control) -> Int? {
        if c == .brightness { top = [:] }  // the monitors can be different ones now
        for (i, s) in services().enumerated() { if let v = read(c, from: s, i) { return v } }
        return nil
    }

    /// Sets every external monitor. The value is 0 to 100 and is scaled to the monitor's own range.
    @discardableResult
    static func set(_ c: Control, _ value: Int) -> Bool {
        var any = false
        for (i, s) in services().enumerated() {
            if top[key(i, c)] == nil && read(c, from: s, i) == nil { top[key(i, c)] = 100 }  // no answer: assume 100 until the next refresh
            let v = Swift.max(0, Swift.min(100, value)) * (top[key(i, c)] ?? 100) / 100
            let high = UInt8(truncatingIfNeeded: v >> 8), low = UInt8(truncatingIfNeeded: v)
            for _ in 0..<2 where send([0x84, 0x03, c.rawValue, high, low], to: s) { any = true; break }
            usleep(50_000)
        }
        return any
    }
}
