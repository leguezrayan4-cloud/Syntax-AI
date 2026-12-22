import Foundation

enum Config {
    // Adresse publique du serveur et clé API : doivent correspondre aux variables du serveur.
    static let serverURL = URL(string: "https://syntax-server-render.onrender.com")!
    static let apiKey = "04a17f346897dd6bf597acc6d6aa2d1feb7ab679ea81b5caf55d004a6fbe3759"
}

enum AppVersion {
    static let current = "1.0.0.2"
}
