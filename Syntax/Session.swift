import Foundation
import Security
import LocalAuthentication

enum Session {
    static var token: String? {
        get { Keychain.read("authToken") }
        set {
            if let v = newValue { Keychain.save(v, "authToken") } else { Keychain.delete("authToken") }
        }
    }

    /// Identifiant d'appareil pour le mode invité (dossier séparé sur le serveur).
    static var guestID: String {
        if let g = UserDefaults.standard.string(forKey: "guestID") { return g }
        let g = UUID().uuidString.lowercased()
        UserDefaults.standard.set(g, forKey: "guestID")
        return g
    }

    static var faceIDEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: AppSettings.faceIDKey) }
        set { UserDefaults.standard.set(newValue, forKey: AppSettings.faceIDKey) }
    }
}

enum Keychain {
    private static let service = "com.leguezrayan.syntax"

    static func save(_ value: String, _ key: String) {
        delete(key)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(q as CFDictionary)
    }
}

/// Authentification biométrique (Face ID / Touch ID) avec repli sur le code de l'iPhone.
enum BiometricAuth {
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

/// Verrou d'une conversation : Face ID (ou code) demandé pour l'ouvrir / la déverrouiller.
enum ChatLock {
    static func authenticate() async -> Bool {
        await BiometricAuth.authenticate(reason: "Ouvrir cette conversation verrouillée")
    }
}

/// Face ID demandé pour confirmer l'activation ou la désactivation du verrouillage de l'app.
enum FaceIDAuth {
    static func authenticate(reason: String) async -> Bool {
        await BiometricAuth.authenticate(reason: reason)
    }
}
