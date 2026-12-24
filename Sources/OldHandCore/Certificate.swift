import CryptoKit
import Foundation
import Security

/// The Mac's own certificate, made with the openssl that ships with macOS.
///
/// A fresh authority signs exactly one certificate and then its private key is deleted.
/// A tablet that trusts the authority is therefore trusting this one certificate and nothing else, ever.
public final class CertificateStore {
    private let folder: URL
    private var marker: URL { folder.appendingPathComponent("enabled") }
    private var identityFile: URL { folder.appendingPathComponent("identity.p12") }
    private var authorityFile: URL { folder.appendingPathComponent("authority.der") }
    private var hostFile: URL { folder.appendingPathComponent("host") }
    /// Apple refuses server certificates that last longer than 825 days.
    static let days = 820
    /// Apple's importer wants a password. The file's permissions are what protect it, not this.
    private static let passphrase = "oldhand"

    public init(directory: URL) { folder = directory.appendingPathComponent("tls") }

    public var isEnabled: Bool { FileManager.default.fileExists(atPath: marker.path) }

    public func setEnabled(_ on: Bool) throws {
        try makeFolder()
        if on { try Data().write(to: marker) } else if isEnabled { try FileManager.default.removeItem(at: marker) }
    }

    /// The public half, which tablets install.
    public var authority: Data? { try? Data(contentsOf: authorityFile) }

    public var fingerprint: String? {
        authority.map { SHA256.hash(data: $0).map { String(format: "%02X", $0) }.joined(separator: " ") }
    }

    /// Makes a certificate if there is none, if the Mac was renamed, or if the old one is about to expire.
    /// Returns true if tablets need to install a new one.
    public func prepare(host: String) throws -> Bool {
        let host = host.lowercased()
        guard host.count <= 200, !host.isEmpty, host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }) else {
            throw BoardError("This Mac's name cannot go in a certificate.")
        }
        let files = FileManager.default
        if (try? String(contentsOf: hostFile, encoding: .utf8)) == host, files.fileExists(atPath: identityFile.path), authority != nil,
           let made = try? files.attributesOfItem(atPath: identityFile.path)[.modificationDate] as? Date,
           Date().timeIntervalSince(made) < Double(Self.days - 30) * 86400 {
            return false
        }
        try generate(host: host)
        return true
    }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    private func generate(host: String) throws {
        let files = FileManager.default
        try makeFolder()
        let work = folder.appendingPathComponent("work-" + UUID().uuidString)
        try files.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Takes the authority's private key with it, on success and on failure.
        defer { try? files.removeItem(at: work) }

        // A common name holds at most 64 characters. The real name is in subjectAltName.
        let short = String(host.prefix(40))
        // Names live in the config because macOS's openssl ignores -subj when prompt is off.
        func config(_ name: String) -> Data { Data("""
        [req]
        distinguished_name = dn
        prompt = no
        [dn]
        CN = \(name)
        [authority]
        basicConstraints = critical,CA:TRUE,pathlen:0
        keyUsage = critical,keyCertSign
        subjectKeyIdentifier = hash
        [server]
        basicConstraints = critical,CA:FALSE
        keyUsage = critical,digitalSignature,keyEncipherment
        extendedKeyUsage = serverAuth
        subjectKeyIdentifier = hash
        authorityKeyIdentifier = keyid
        subjectAltName = DNS:\(host),DNS:localhost
        """.utf8) }
        try config("Old Hand on \(short)").write(to: work.appendingPathComponent("ca.cnf"))
        try config(short).write(to: work.appendingPathComponent("server.cnf"))
        let days = String(Self.days)
        try openssl(work, ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", days, "-config", "ca.cnf",
                           "-extensions", "authority", "-set_serial", Self.serial(),
                           "-keyout", "ca.key", "-out", "ca.pem"])
        try openssl(work, ["req", "-new", "-newkey", "rsa:2048", "-nodes", "-sha256", "-config", "server.cnf",
                           "-keyout", "server.key", "-out", "server.csr"])
        try openssl(work, ["x509", "-req", "-in", "server.csr", "-CA", "ca.pem", "-CAkey", "ca.key", "-set_serial", Self.serial(),
                           "-sha256", "-days", days, "-extfile", "server.cnf", "-extensions", "server", "-out", "server.pem"])
        try openssl(work, ["pkcs12", "-export", "-inkey", "server.key", "-in", "server.pem", "-name", "Old Hand",
                           "-passout", "pass:" + Self.passphrase, "-out", "identity.p12"])
        try openssl(work, ["x509", "-in", "ca.pem", "-outform", "DER", "-out", "authority.der"])

        // The host file goes last. Without it the set counts as unfinished and is made again.
        try? files.removeItem(at: hostFile)
        for (name, target) in [("identity.p12", identityFile), ("authority.der", authorityFile)] {
            let data = try Data(contentsOf: work.appendingPathComponent(name))
            try data.write(to: target, options: .atomic)
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        }
        try Data(host.utf8).write(to: hostFile, options: .atomic)
    }

    private static func serial() -> String {
        "0x4" + (0..<15).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    private func openssl(_ folder: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw BoardError("Could not make a certificate (openssl \(arguments[0]) failed).") }
    }

    public func identity() throws -> SecIdentity {
        var options: [CFString: Any] = [kSecImportExportPassphrase: Self.passphrase]
        // Older systems can only import through the login keychain.
        if #available(macOS 15.0, *) { options[kSecImportToMemoryOnly] = true }
        var items: CFArray?
        let status = SecPKCS12Import(try Data(contentsOf: identityFile) as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess, let first = (items as? [[String: Any]])?.first,
              let identity = first[kSecImportItemIdentity as String] else {
            throw BoardError("Could not read this Mac's certificate (error \(status)).")
        }
        return identity as! SecIdentity
    }
}
