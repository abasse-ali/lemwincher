import Foundation
import Observation

/// Dit quand une version plus récente de l'app est prête (publiée sur GitHub avec son catalogue AltStore).
@Observable
final class UpdateWatch {
    static let shared = UpdateWatch()

    struct Release: Codable, Equatable {
        var number: Int
        /// Ce qu'elle apporte, en une ligne.
        var news: String
    }

    /// Une version plus récente que celle-ci.
    private(set) var available: Release?
    /// AltStore est sur l'iPhone (relu à chaque retour dans l'app : il a pu être installé entre-temps).
    private(set) var hasAltStore = false
    /// Captures d'écran des tests d'interface : nouvelle version et installation par AltStore, sans les vraies.
    static let isDemo = ProcessInfo.processInfo.arguments.contains("-nouvelle-version")

    static let page = URL(string: "https://github.com/abasse-ali/lemwincher/releases/latest")!
    private static let latest = URL(string: "https://api.github.com/repos/abasse-ali/lemwincher/releases/latest")!
    private static let releaseKey = "derniereVersion"
    private static let dateKey = "derniereVersionLueLe"
    private static let seenKey = "derniereVersionAnnoncee"

    /// Numéro de cette version (celui de sa compilation sur GitHub).
    static var current: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    /// Une version plus récente dont l'utilisateur n'a encore rien su, ni ici ni par une notification.
    var unseen: Release? {
        available.flatMap { $0.number > UserDefaults.standard.integer(forKey: Self.seenKey) ? $0 : nil }
    }

    func markSeen() {
        guard let available else { return }
        UserDefaults.standard.set(available.number, forKey: Self.seenKey)
    }

    /// Regarde deux fois par jour au plus (`force` : tout de suite) ; ce qui a été trouvé est gardé.
    /// Renvoie false si GitHub n'a pas répondu.
    @MainActor
    @discardableResult
    func look(force: Bool = false, every interval: TimeInterval = 12 * 3600) async -> Bool {
        hasAltStore = Self.isDemo || AltStore.isInstalled
        guard !ProcessInfo.processInfo.arguments.contains("-uitest") else {
            if Self.isDemo {
                available = Release(number: Self.current + 1, news: "Prix affichés plus vite, carte plus lisible.")
            }
            return true
        }
        let defaults = UserDefaults.standard
        show(defaults.data(forKey: Self.releaseKey).flatMap { try? JSONDecoder().decode(Release.self, from: $0) })
        let last = defaults.object(forKey: Self.dateKey) as? Date ?? .distantPast
        guard force || abs(Date().timeIntervalSince(last)) > interval else { return true }

        var request = URLRequest(url: Self.latest)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await HTTP.session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = Self.release(in: data) else { return false }
        defaults.set(try? JSONEncoder().encode(release), forKey: Self.releaseKey)
        defaults.set(Date(), forKey: Self.dateKey)
        show(release)
        return true
    }

    private func show(_ release: Release?) {
        available = release.flatMap { $0.number > Self.current ? $0 : nil }
    }

    /// Le numéro est dans l'étiquette (« v60 » → 60), les nouveautés sur la première ligne des notes.
    static func release(in data: Data) -> Release? {
        struct Answer: Decodable {
            let tag_name: String
            let body: String?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              let number = Int(answer.tag_name.drop { !$0.isNumber }) else { return nil }
        let line = (answer.body ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        // Sans le numéro de la modification sur GitHub (« … (#12) »).
        let news = line.replacingOccurrences(of: #"\s*\(#\d+\)$"#, with: "", options: .regularExpression)
        return Release(number: number, news: news)
    }
}
