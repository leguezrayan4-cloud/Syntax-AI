import Foundation

enum Config {
    // Adresse publique du serveur (ngrok) et clé : doivent correspondre au .env du serveur.
    static let serverURL = URL(string: "https://syntax-server-render.onrender.com")!
    static let apiKey = "METS_ICI_TA_NOUVELLE_SYNTAX_API_KEY"
}
