// Grey mode: the macOS colour filter from System Settings > Accessibility > Display, on every screen.
// The Ctrl+Option+G shortcut switches the same filter, so both always agree.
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

    static func set(_ on: Bool) {
        guard on != self.on, let enable, let setType, let applyNow else { return }
        setType(colour, greyscale)
        enable(colour, on)
        applyNow(8)
    }
}
