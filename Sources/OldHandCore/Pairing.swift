import Foundation

/// Pairing is shut unless someone at the Mac opens it. An open window lasts five minutes,
/// admits one device, and closes after five wrong guesses.
public final class Pairing {
    public static let lifetime: TimeInterval = 300
    public static let maxAttempts = 5

    public private(set) var code: String?
    private var expires = Date.distantPast
    private var failures = 0
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) { self.now = now }

    public var isOpen: Bool { code != nil && now() < expires }

    public func open() -> String {
        let fresh = String(format: "%06d", Int.random(in: 0...999_999))
        code = fresh
        expires = now().addingTimeInterval(Self.lifetime)
        failures = 0
        return fresh
    }

    public func close() { code = nil }

    public func redeem(_ attempt: String) -> Bool {
        guard isOpen, let code else { return false }
        if attempt == code {
            close()
            return true
        }
        failures += 1
        if failures >= Self.maxAttempts { close() }
        return false
    }
}
