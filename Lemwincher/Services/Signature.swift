import Foundation

/// Jusqu'à quand iOS laisse ouvrir l'app. Avec un identifiant Apple gratuit, c'est sept jours : la date est dans
/// le profil ajouté à l'app par AltStore ou Sideloadly. Après, iOS dit que Lemwincher n'est plus disponible ;
/// rien n'est perdu : la réinstaller par-dessus (sans la supprimer) rend tout.
enum Signature {
    /// nil si l'app a été signée autrement (rien à surveiller).
    static let end: Date? = {
        if UpdateWatch.isDemo { return Date().addingTimeInterval(6.2 * 86_400) }
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expiry(in: data)
    }()

    /// AltStore laisse cette clé dans les apps qu'il signe. Il les renouvelle ensuite de l'extérieur, sans les
    /// modifier : la date inscrite dans l'app reste la première, et la vraie n'est connue que d'AltStore.
    static let byAltStore = UpdateWatch.isDemo || Bundle.main.object(forInfoDictionaryKey: "ALTBundleIdentifier") != nil

    enum Situation: Equatable {
        case until(Date)
        /// Renouvelée depuis ou non, elle s'ouvre au moins jusque-là.
        case atLeast(Date)
        /// Elle s'ouvre encore après sa date : AltStore l'a renouvelée.
        case renewed
    }

    static func situation(_ end: Date, byAltStore: Bool, now: Date = Date()) -> Situation {
        guard byAltStore else { return .until(end) }
        return end > now ? .atLeast(end) : .renewed
    }

    /// Quand penser à AltStore, quoi qu'il ait fait entre-temps : la veille de la première fin, puis tous les six jours.
    static func weekly(from end: Date, count: Int, now: Date = Date()) -> [Date] {
        let first = end.addingTimeInterval(-86_400)
        let period = 6 * 86_400.0
        let gone = max(0, (now.timeIntervalSince(first) / period).rounded(.up))
        return (0..<count).map { first.addingTimeInterval((gone + Double($0)) * period) }
    }

    /// Le profil est une enveloppe signée autour d'une liste de propriétés ordinaire.
    static func expiry(in profile: Data) -> Date? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let stop = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex)
        else { return nil }
        let plist = Data(profile[start.lowerBound..<stop.upperBound])
        let content = try? PropertyListSerialization.propertyList(from: plist, format: nil)
        return (content as? [String: Any])?["ExpirationDate"] as? Date
    }

    enum Urgency { case calm, soon, now }

    static func urgency(_ end: Date, now: Date = Date()) -> Urgency {
        let left = end.timeIntervalSince(now)
        return left < 86_400 ? .now : left < 2.5 * 86_400 ? .soon : .calm
    }

    /// « 6 jours », « 1 jour », « 5 h », « 20 min ».
    static func left(_ end: Date, now: Date = Date()) -> String {
        let seconds = Int(max(0, end.timeIntervalSince(now)))
        let days = seconds / 86_400
        if days >= 1 { return "\(days) jour\(days > 1 ? "s" : "")" }
        if seconds >= 3600 { return "\(seconds / 3600) h" }
        return "\(max(1, seconds / 60)) min"
    }

    /// « mardi 6 janvier à 07:58 »
    static func day(_ date: Date) -> String { format(date, "EEEE d MMMM 'à' HH:mm") }

    /// « 6 janvier »
    static func date(_ date: Date) -> String { format(date, "d MMMM") }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    /// Pas au milieu de la nuit : entre 9 h et 21 h, toujours plus tôt plutôt que plus tard.
    static func daytime(_ date: Date, calendar: Calendar = .current) -> Date {
        let hour = calendar.component(.hour, from: date)
        if hour >= 21 { return calendar.date(bySettingHour: 20, minute: 30, second: 0, of: date) ?? date }
        if hour < 9, let eve = calendar.date(byAdding: .day, value: -1, to: date) {
            return calendar.date(bySettingHour: 20, minute: 30, second: 0, of: eve) ?? date
        }
        return date
    }
}

/// Jusqu'à quand l'app s'ouvre, et que faire d'ici là, dans les mots de l'app.
struct Renewal: Equatable {
    let situation: Signature.Situation
    var now = Date()

    /// nil si l'app a été signée autrement : rien à renouveler.
    static var current: Renewal? {
        Signature.end.map { Renewal(situation: Signature.situation($0, byAltStore: Signature.byAltStore)) }
    }

    /// Jamais « maintenant » avec AltStore : il a pu renouveler l'app sans qu'elle le sache.
    var urgency: Signature.Urgency {
        switch situation {
        case .until(let end): return Signature.urgency(end, now: now)
        case .atLeast(let end): return Signature.urgency(end, now: now) == .calm ? .calm : .soon
        case .renewed: return .calm
        }
    }

    var title: String {
        switch situation {
        case .until(let end):
            return urgency == .calm ? "Installée jusqu'au \(Signature.date(end))" : "À renouveler avant \(Signature.day(end))"
        case .atLeast(let end):
            return urgency == .calm ? "Installée jusqu'au \(Signature.date(end)) au moins" : "À vérifier avant \(Signature.day(end))"
        case .renewed:
            return "Renouvelée par AltStore"
        }
    }

    /// Le jour et l'heure de fin.
    var end: Date? {
        switch situation {
        case .until(let end), .atLeast(let end): return end
        case .renewed: return nil
        }
    }

    var advice: String {
        switch situation {
        case .until where urgency == .calm:
            return "Le PC la renouvelle tout seul quand il est allumé, Sideloadly lancé, avec l'iPhone branché ou sur le même Wi-Fi."
        case .until:
            return "Branchez l'iPhone au PC allumé, Sideloadly lancé. Vos données sont gardées, même après cette date : ne supprimez pas l'app."
        case .atLeast where urgency == .calm:
            return "AltStore Classic la renouvelle sans PC. La date exacte est sur sa page My Apps."
        case .atLeast:
            return "Dans AltStore Classic, page My Apps, touchez Refresh All (Wi-Fi allumé, LocalDevVPN connecté). Déjà fait ? La date y est plus lointaine. Ne supprimez pas l'app."
        case .renewed:
            return "La date exacte est dans AltStore Classic, page My Apps. Pour la repousser : Refresh All (Wi-Fi allumé, LocalDevVPN connecté)."
        }
    }
}

/// Rappels avant la fin de l'installation (notifications locales).
extension Signature {
    static let remindersKey = "rappelsRenouvellement"
    private static let countdown = ["signature-2-jours", "signature-1-jour", "signature-3-heures"]
    private static let weeklyIDs = (1...4).map { "signature-semaine-\($0)" }

    /// Rappels voulus (oui par défaut ; bouton dans Réglages › Installation).
    static var wantsReminders: Bool {
        UserDefaults.standard.object(forKey: remindersKey) as? Bool ?? true
    }

    /// Remplace les rappels par ceux de la signature présente. Ils restent justes si l'app a été renouvelée
    /// entre-temps sans être ouverte : iOS ne peut pas les prévenir.
    static func planReminders() {
        Notifier.cancel(countdown + weeklyIDs)
        guard wantsReminders, let end else { return }
        if byAltStore {
            for (id, date) in zip(weeklyIDs, weekly(from: end, count: weeklyIDs.count)) {
                Notifier.schedule(id: id, title: "Lemwincher : renouvellement de la semaine",
                                  body: "Dans AltStore Classic, page My Apps, touchez Refresh All (Wi-Fi allumé, LocalDevVPN connecté). Si c'est déjà fait, rien à faire.",
                                  at: daytime(date))
            }
            return
        }
        let renew = "Branchez l'iPhone au PC allumé, Sideloadly lancé. Déjà fait ? Ouvrez l'app : la nouvelle date s'affiche. Ne la supprimez pas."
        for (id, before, title) in [
            (countdown[0], 2 * 86_400.0, "Lemwincher s'arrête dans 2 jours"),
            (countdown[1], 86_400.0, "Lemwincher s'arrête demain"),
            (countdown[2], 3 * 3600.0, "Lemwincher s'arrête dans 3 heures"),
        ] {
            Notifier.schedule(id: id, title: "\(title), sauf si elle a été renouvelée", body: renew,
                              at: daytime(end.addingTimeInterval(-before)))
        }
    }
}
