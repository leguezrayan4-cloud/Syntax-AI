import Foundation
import CryptoKit

/// Stockage local chiffré, générique : base du « système hors-ligne sécurisé » (point 7).
/// Chaque section de l'app (Notes, Rappels, futures sections…) l'utilise pour garder ses
/// données sur l'appareil, lisibles hors-ligne, mais illisibles si on sort juste le fichier
/// du bac à sable de l'app (le fichier sur disque est un blob AES-GCM, pas du JSON brut).
///
/// La clé de chiffrement vit dans le Keychain (jamais sur disque en clair, jamais sauvegardée
/// dans l'iCloud Backup grâce à `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), générée une
/// seule fois par appareil.
enum SecureStore {
    private static func folder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("SyntaxSecure", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func fileURL(_ name: String) -> URL {
        let safe = String(name.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
        return folder().appendingPathComponent("\(safe).enc")
    }

    /// Clé AES-256 unique à l'appareil, créée au premier appel et conservée dans le Keychain.
    private static var deviceKey: SymmetricKey {
        let account = "secureStoreKey"
        if let hex = Keychain.read(account), let data = Data(hexString: hex) {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        let hex = key.withUnsafeBytes { Data($0) }.hexString
        Keychain.save(hex, account)
        return key
    }

    /// Lit et déchiffre une collection ; retourne `[]` si le fichier n'existe pas encore
    /// ou si la clé/le format ne correspond pas (fichier corrompu : on repart propre plutôt
    /// que de faire planter l'app).
    static func load<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let sealed = try? Data(contentsOf: fileURL(name)) else { return nil }
        do {
            let box = try AES.GCM.SealedBox(combined: sealed)
            let plain = try AES.GCM.open(box, using: deviceKey)
            return try JSONDecoder().decode(T.self, from: plain)
        } catch {
            return nil
        }
    }

    /// Chiffre et écrit une collection, en remplaçant l'ancien fichier de façon atomique.
    @discardableResult
    static func save<T: Encodable>(_ name: String, _ value: T) -> Bool {
        guard let plain = try? JSONEncoder().encode(value) else { return false }
        do {
            let box = try AES.GCM.seal(plain, using: deviceKey)
            guard let combined = box.combined else { return false }
            try combined.write(to: fileURL(name), options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    static func clear(_ name: String) {
        try? FileManager.default.removeItem(at: fileURL(name))
    }
}

private extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }

    init?(hexString: String) {
        var data = Data(capacity: hexString.count / 2)
        var index = hexString.startIndex
        while index < hexString.endIndex {
            guard let next = hexString.index(index, offsetBy: 2, limitedBy: hexString.endIndex) else { return nil }
            guard let byte = UInt8(hexString[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        self = data
    }
}
