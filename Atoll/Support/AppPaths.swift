import Foundation
import Security

enum AppPaths {
    static let apiPort: UInt16 = 47821

    static var supportDirectory: URL {
        get throws { try BoardDatabase.defaultDirectory() }
    }

    static var tokenURL: URL {
        get throws { try supportDirectory.appendingPathComponent("api-token") }
    }

    static var inboxDirectory: URL {
        get throws { try supportDirectory.appendingPathComponent("inbox", isDirectory: true) }
    }

    static func loadOrCreateToken() throws -> String {
        let url = try tokenURL
        if let existing = try? String(contentsOf: url, encoding: .utf8) {
            let token = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty { return token }
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw BoardError.database("无法生成本地令牌")
        }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        try token.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return token
    }
}
