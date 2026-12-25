import UIKit

/// AltStore installe et renouvelle l'app sur l'iPhone lui-même, sans PC (étapes dans README.md).
@MainActor
enum AltStore {
    /// Page de Lemwincher dans AltStore, d'après le catalogue publié avec chaque version (tools/altstore.py).
    /// AltStore propose d'ajouter le catalogue s'il ne l'a pas encore.
    static let page = URL(string: "altstore-classic://source?url=https://github.com/abasse-ali/lemwincher/releases/latest/download/altstore.json")!
    static let guide = URL(string: "https://github.com/abasse-ali/lemwincher#avec-altstore-sans-pc")!

    /// iOS ne répond que pour les liens déclarés dans LSApplicationQueriesSchemes (Config/Lemwincher-Info.plist).
    static var isInstalled: Bool { UIApplication.shared.canOpenURL(page) }
}
