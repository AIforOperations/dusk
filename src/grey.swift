// Grey mode: the macOS colour filter from System Settings > Accessibility > Display, on every screen.
// It is the same filter as in System Settings, so both always agree.
// The calls are private, so they are looked up at run time: without them Dusk works, only grey does nothing.
import Foundation

enum Grey {
    private static let colour: Int32 = 1, greyscale: Int32 = 1

    private static func find<T>(_ library: String, _ name: String, _ type: T.Type) -> T? {
        guard let h = dlopen(library, RTLD_LAZY), let f = dlsym(h, name) else { return nil }
        return unsafeBitCast(f, to: type)
    }
    private static let media = "/System/Library/Frameworks/MediaAccessibility.framework/MediaAccessibility"
    private static let access = "/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess"
    private static let isEnabled = find(media, "MADisplayFilterPrefGetCategoryEnabled", (@convention(c) (Int32) -> Bool).self)
    private static let enable = find(media, "MADisplayFilterPrefSetCategoryEnabled", (@convention(c) (Int32, Bool) -> Void).self)
    private static let type = find(media, "MADisplayFilterPrefGetType", (@convention(c) (Int32) -> Int32).self)
    private static let setType = find(media, "MADisplayFilterPrefSetType", (@convention(c) (Int32, Int32) -> Void).self)
    private static let applyNow = find(access, "_UniversalAccessDStart", (@convention(c) (Int32) -> Void).self)

    static var on: Bool { isEnabled?(colour) == true && type?(colour) == greyscale }

    /// The person's own filter, noted before Dusk changes it. It is saved, so it also survives a crash.
    private static var own: [Int]? {
        get { UserDefaults.standard.array(forKey: "ownFilter") as? [Int] }
        set { UserDefaults.standard.set(newValue, forKey: "ownFilter") }
    }

    /// Drops the note when grey was switched off outside Dusk, so a later filter is never taken for ours.
    static func forgetIfOff() { if !on && own != nil { own = nil } }

    /// True while the grey on the screen was switched on by Dusk.
    static var isOurs: Bool { own != nil && on }

    static func switchOn() {
        guard !on, let isEnabled, let type else { return }
        own = [isEnabled(colour) ? 1 : 0, Int(type(colour))]
        change(to: true, greyscale)
    }

    /// Puts the person's own filter back. At launch it repairs a grey that a crash left on.
    static func switchOff() {
        guard on else { own = nil; return }
        if let own, own.count == 2 { change(to: own[0] == 1, Int32(own[1])) } else { change(to: false, greyscale) }
        own = nil
    }

    private static func change(to enabled: Bool, _ newType: Int32) {
        guard let enable, let setType, let applyNow else { return }
        setType(colour, newType)
        enable(colour, enabled)
        applyNow(8)
    }
}
