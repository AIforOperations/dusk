// Red mode through colour profiles, for the redswitch command when Dusk does not run.
// Dusk itself uses tint.swift and shares only the levels and the state file.
// For each display it copies that display's own factory colour profile, limits
// green and blue in the copy (vcgt tag), and makes the copy the active profile.
import ColorSync
import CoreGraphics
import Foundation

enum RedLevel: String, CaseIterable, Codable {
    case off, light, medium, deep

    /// Highest green and blue output, 0 to 1. Red is never limited.
    var limits: (green: Double, blue: Double) {
        switch self {
        case .off: return (1, 1)
        case .light: return (0.55, 0.25)
        case .medium: return (0.35, 0.10)
        case .deep: return (0.15, 0.00)
        }
    }
}

enum RedEngine {
    /// redswitch sends this to Dusk when Dusk runs; the object is the level.
    static let message = Notification.Name("io.aiforoperations.dusk.red")
    static let appID = "io.aiforoperations.dusk"
    static let profileDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/ColorSync/Profiles")
    static let stateFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/share/redmode/state")

    static var current: RedLevel {
        let s = (try? String(contentsOf: stateFile, encoding: .utf8)) ?? ""
        return RedLevel(rawValue: s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .off
    }

    static func displays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &n) == .success else { return [] }
        return Array(ids.prefix(Int(n)))
    }

    /// Returns false when no display accepted the level. Safe to repeat: a display that
    /// already has the level is not touched, and "off" touches only displays that are red.
    @discardableResult
    static func apply(_ level: RedLevel) -> Bool {
        let all = displays()
        var failed = all.filter { !apply(level, to: $0) }
        if !failed.isEmpty {
            usleep(200_000)
            failed = failed.filter { !apply(level, to: $0) }
        }
        guard failed.count < all.count else { return false }
        save(level)
        return true
    }

    static func save(_ level: RedLevel) {
        try? FileManager.default.createDirectory(
            at: stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (level.rawValue + "\n").write(to: stateFile, atomically: true, encoding: .utf8)
    }

    /// The colour profile each display had before red mode, by display UUID. Empty text: none was set.
    private static let originalsFile = stateFile.deletingLastPathComponent().appendingPathComponent("originals.json")
    private static var originals: [String: String] {
        get { (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: originalsFile))) ?? [:] }
        set {
            try? FileManager.default.createDirectory(
                at: originalsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(newValue).write(to: originalsFile, options: .atomic)
        }
    }

    private static func url(_ v: Any?) -> URL? {
        if let u = v as? URL { return u }
        return (v as? String).flatMap { URL(string: $0) }
    }

    private static func isRed(_ u: URL?) -> Bool {
        guard let n = u?.lastPathComponent else { return false }
        return n.hasPrefix("Dusk Red ") || ["Red Light.icc", "Red Medium.icc", "Red Deep.icc"].contains(n)
    }

    private static func apply(_ level: RedLevel, to display: CGDirectDisplayID) -> Bool {
        let cls = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue(),
              let name = CFUUIDCreateString(nil, uuid) as String?,
              let info = ColorSyncDeviceCopyDeviceInfo(cls, uuid)?.takeRetainedValue() as? [String: Any],
              let factory = info["FactoryProfiles"] as? [String: Any],
              let rawID = factory["DeviceDefaultProfileID"],
              let entry = factory["\(rawID)"] as? [String: Any],
              let factoryURL = url(entry["DeviceProfileURL"])
        else { return false }
        let id = "\(rawID)"
        let now = url((info["CustomProfiles"] as? [String: Any])?[id])

        func use(_ value: CFTypeRef) -> Bool {
            ColorSyncDeviceSetCustomProfiles(cls, uuid, [id: value] as CFDictionary)
        }

        if level == .off {
            guard isRed(now) else { return true }
            let saved = originals[name] ?? ""
            let back = URL(string: saved).flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            guard back.map({ use($0 as CFURL) }) ?? (use(kCFNull) || use(factoryURL as CFURL)) else { return false }
            originals[name] = nil
            return true
        }

        if !isRed(now) { originals[name] = now?.absoluteString ?? "" }
        let target = profileDir.appendingPathComponent("Dusk Red \(level.rawValue.capitalized) \(name).icc")
        if now?.path == target.path { return true }
        let saved = URL(string: originals[name] ?? "")
        for base in [saved, factoryURL].compactMap({ $0 }) where makeProfile(level, base: base, to: target) {
            return use(target as CFURL)
        }
        return false
    }

    private static func makeProfile(_ level: RedLevel, base: URL, to url: URL) -> Bool {
        guard let d = try? Data(contentsOf: base), d.count > 132 else { return false }
        let b = [UInt8](d)
        func u32(_ o: Int) -> Int { b[o..<o + 4].reduce(0) { $0 << 8 | Int($1) } }
        func be(_ v: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - 8 * $0)) } }

        let count = u32(128)
        guard count > 0, count < 200, 132 + count * 12 <= b.count else { return false }
        var tags: [(sig: String, data: [UInt8])] = []
        for i in 0..<count {
            let o = 132 + i * 12
            let start = u32(o + 4), size = u32(o + 8)
            guard start + size <= b.count else { return false }
            let sig = String(decoding: b[o..<o + 4], as: UTF8.self)
            if sig == "vcgt" || sig == "desc" || sig == "dscm" { continue }
            tags.append((sig, Array(b[start..<start + size])))
        }

        let title = Array("Red \(level.rawValue.capitalized)".utf8) + [0]
        tags.append(("desc", Array("desc".utf8) + be(0) + be(title.count) + title
            + [UInt8](repeating: 0, count: 78)))
        let (g, bl) = level.limits
        let one = 65536
        let curve = [one, 0, one, one, 0, Int(g * 65536), one, 0, Int(bl * 65536)]
        tags.append(("vcgt", Array("vcgt".utf8) + be(0) + be(1) + curve.flatMap(be)))

        var table: [UInt8] = be(tags.count), body: [UInt8] = []
        let bodyStart = 132 + tags.count * 12
        for t in tags {
            table += Array(t.sig.utf8) + be(bodyStart + body.count) + be(t.data.count)
            body += t.data
            while body.count % 4 != 0 { body.append(0) }
        }
        var head = Array(b[0..<128])
        head.replaceSubrange(0..<4, with: be(bodyStart + body.count))
        head.replaceSubrange(84..<100, with: [UInt8](repeating: 0, count: 16)) // profile checksum

        do {
            try FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)
            try Data(head + table + body).write(to: url, options: .atomic)
            return true
        } catch { return false }
    }
}
