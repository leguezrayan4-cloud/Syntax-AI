import Foundation

/// Une écriture faite sans réseau (notes ou rappels). Elle est gardée sur le téléphone
/// et renvoyée au serveur, dans l'ordre, dès que la connexion revient.
struct PendingWrite: Codable {
    let method: String
    let path: String
    /// Corps JSON encodé en données, pour pouvoir le stocker tel quel.
    let body: Data?

    init(method: String, path: String, body: [String: Any]?) {
        self.method = method
        self.path = path
        self.body = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
    }

    var jsonBody: [String: Any]? {
        body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}
