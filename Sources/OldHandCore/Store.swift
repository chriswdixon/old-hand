import CryptoKit
import Foundation

public struct Device: Codable, Equatable {
    public let id: String
    public let name: String
    public let tokenHash: String
    public let pairedAt: Date
}

/// Reads and writes the two JSON files Old Hand owns. Not thread safe: the router's queue owns it.
public final class Store {
    public let directory: URL
    public private(set) var board: Board
    public private(set) var devices: [Device]
    /// Goes up on every save, so a pad knows to fetch the board again.
    public private(set) var revision = Int(Date().timeIntervalSince1970)

    private var boardFile: URL { directory.appendingPathComponent("board.json") }
    private var devicesFile: URL { directory.appendingPathComponent("devices.json") }
    public var customCSS: URL { directory.appendingPathComponent("custom.css") }

    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        board = .starter
        devices = []
        if let loaded: Board = Self.load(directory.appendingPathComponent("board.json"), check: { try $0.validate() }) {
            board = loaded
        }
        if let loaded: [Device] = Self.load(directory.appendingPathComponent("devices.json"), check: { _ in }) {
            devices = loaded
        }
    }

    /// A file that cannot be read is moved aside, never overwritten: somebody typed that by hand.
    private static func load<T: Decodable>(_ file: URL, check: (T) throws -> Void) -> T? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        do {
            let value = try JSONDecoder().decode(T.self, from: Data(contentsOf: file))
            try check(value)
            return value
        } catch {
            let aside = file.deletingPathExtension().appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
            NSLog("Old Hand could not use %@ (%@). Moved it to %@.", file.lastPathComponent, "\(error)", aside.lastPathComponent)
            return nil
        }
    }

    private func write<T: Encodable>(_ value: T, to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    public func save(_ new: Board) throws {
        try new.validate()
        try write(new, to: boardFile)
        board = new
        revision += 1
    }

    private var images: URL { directory.appendingPathComponent("images") }

    /// Named after its contents, so the same picture is only kept once.
    public func saveImage(_ png: Data) throws -> String {
        guard png.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { throw BoardError("That is not a picture Old Hand can use.") }
        guard png.count <= 700_000 else { throw BoardError("That picture is too big.") }
        let id = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try png.write(to: images.appendingPathComponent(id + ".png"), options: .atomic)
        return id
    }

    /// Checked before it goes anywhere near a path.
    static func isImageID(_ id: String) -> Bool { id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }

    public func image(_ id: String) -> Data? {
        Self.isImageID(id) ? try? Data(contentsOf: images.appendingPathComponent(id + ".png")) : nil
    }

    /// Returns the token once. Only its hash is kept.
    public func addDevice(name: String) throws -> String {
        let token = Self.randomToken()
        let clean = String(name.filter { !$0.isNewline }.prefix(40))
        let device = Device(id: UUID().uuidString, name: clean.isEmpty ? "Tablet" : clean,
                            tokenHash: Self.hash(token), pairedAt: Date())
        try write(devices + [device], to: devicesFile)
        devices.append(device)
        return token
    }

    public func device(token: String) -> Device? {
        let hash = Self.hash(token)
        return devices.first { $0.tokenHash == hash }
    }

    /// Pass nil to forget every device.
    public func forget(_ id: String?) throws {
        let left = id == nil ? [] : devices.filter { $0.id != id }
        try write(left, to: devicesFile)
        devices = left
    }

    public static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func randomToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &generator)) }.joined()
    }
}
