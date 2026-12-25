import CoreGraphics
import Foundation

/// Calls macOS uses itself. They are private, so each may vanish and each has a fallback, but none needs a permission.
enum SystemCalls {
    private static func find<T>(_ framework: String, _ name: String, as type: T.Type) -> T? {
        guard let library = dlopen("/System/Library/PrivateFrameworks/\(framework)", RTLD_LAZY), let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    static func lockScreen() -> Bool {
        find("login.framework/Versions/Current/login", "SACLockScreenImmediate", as: (@convention(c) () -> Int32).self)?() == 0
    }

    static func switchDarkMode() -> Bool {
        guard let get = find("SkyLight.framework/SkyLight", "SLSGetAppearanceThemeLegacy", as: (@convention(c) () -> Bool).self),
              let set = find("SkyLight.framework/SkyLight", "SLSSetAppearanceThemeLegacy", as: (@convention(c) (Bool) -> Void).self) else { return false }
        set(!get())
        return true
    }

    /// The main display if it can, else the first that can.
    static func changeBrightness(by step: Float) -> Bool {
        let path = "DisplayServices.framework/DisplayServices"
        guard let can = find(path, "DisplayServicesCanChangeBrightness", as: (@convention(c) (UInt32) -> Bool).self),
              let get = find(path, "DisplayServicesGetBrightness", as: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self),
              let set = find(path, "DisplayServicesSetBrightness", as: (@convention(c) (UInt32, Float) -> Int32).self) else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &displays, &count)
        guard let display = ([CGMainDisplayID()] + displays.prefix(Int(count))).first(where: can) else { return false }
        var level: Float = 0
        return get(display, &level) == 0 && set(display, max(0, min(1, level + step))) == 0
    }
}
