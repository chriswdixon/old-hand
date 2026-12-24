import Foundation

public enum WebFiles {
    /// The packaged app keeps them in Contents/Resources/Web. `swift run` uses SwiftPM's bundle.
    public static var directory: URL {
        if let packaged = Bundle.main.resourceURL?.appendingPathComponent("Web"),
           FileManager.default.fileExists(atPath: packaged.appendingPathComponent("pad.html").path) {
            return packaged
        }
        return Bundle.module.bundleURL.appendingPathComponent(
            FileManager.default.fileExists(atPath: Bundle.module.bundleURL.appendingPathComponent("Web").path) ? "Web" : "Contents/Resources/Web")
    }
}
