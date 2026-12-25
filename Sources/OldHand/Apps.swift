import AppKit
import OldHandCore

/// Finds apps by name or bundle identifier, and draws their icons.
enum Apps {
    static func url(for name: String) -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return url }
        // A name, never a path: this is joined to the folders below.
        guard !name.isEmpty, !name.contains("/") else { return nil }
        let file = name.hasSuffix(".app") ? name : name + ".app"
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                       "/System/Volumes/Preboot/Cryptexes/App/System/Applications", "/System/Library/CoreServices",
                       NSHomeDirectory() + "/Applications"]
        return folders.map { URL(fileURLWithPath: $0).appendingPathComponent(file) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func running(_ name: String) -> NSRunningApplication? {
        let bundle = url(for: name).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? name
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
    }

    /// Only the server queue asks, so the cache needs no lock.
    private static var icons: [String: Data] = [:]

    static func icon(for name: String) -> Data? {
        // Safari in /Applications is a link, and a link's icon wears an arrow.
        guard let path = url(for: name)?.resolvingSymlinksInPath().path else { return nil }
        if let hit = icons[path] { return hit }
        let side = 128
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        NSWorkspace.shared.icon(forFile: path).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        let png = bitmap.representation(using: .png, properties: [:])
        icons[path] = png
        return png
    }
}
