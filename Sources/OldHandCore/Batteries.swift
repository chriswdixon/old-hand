import Foundation

public struct Battery: Codable, Equatable {
    public var name: String, level: Int
    public init(name: String, level: Int) { self.name = name; self.level = level }

    /// Reads `system_profiler SPBluetoothDataType -json`. AirPods report each ear and the case, most other things one number.
    public static func bluetooth(_ json: Data) -> [Battery] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let reports = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var found: [Battery] = []
        for device in reports.flatMap({ $0["device_connected"] as? [[String: Any]] ?? [] }) {
            for (name, details) in device {
                guard let details = details as? [String: Any] else { continue }
                for (key, part) in [("Main", ""), ("Left", " left"), ("Right", " right"), ("Case", " case")] {
                    guard let text = details["device_batteryLevel" + key] as? String,
                          let level = Int(text.filter(\.isNumber)), (0...100).contains(level) else { continue }
                    found.append(Battery(name: short(name) + part, level: level))
                }
            }
        }
        return found
    }

    /// "Sam's AirPods Pro" is too long for a tile, and you know whose they are.
    static func short(_ name: String) -> String {
        if name.contains("AirPods Max") { return "AirPods Max" }
        if name.contains("AirPods") { return "AirPods" }
        for mark in ["\u{2019}s ", "'s "] { if let range = name.range(of: mark) { return String(name[range.upperBound...].prefix(24)) } }
        return String(name.prefix(24))
    }
}
