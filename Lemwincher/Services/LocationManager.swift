import Foundation
import CoreLocation
import Observation

/// Position de l'utilisateur (uniquement quand l'app est ouverte).
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    /// Position actuelle, une fois trouvée.
    private(set) var location: CLLocation?
    /// Centre de la zone où chercher. Il suit la position seulement quand elle s'en éloigne d'un kilomètre : à pied ou
    /// en bus, les prix ne sont pas redemandés à chaque coin de rue. Celui de la dernière fois sert dès l'ouverture,
    /// sans attendre le GPS, et quand iOS fait vérifier les prix suivis app fermée.
    private(set) var zone: CLLocation?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var lastError: String?

    private static let zoneKey = "derniereZone"
    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 250
        authorization = manager.authorizationStatus
        if let saved = UserDefaults.standard.array(forKey: Self.zoneKey) as? [Double], saved.count == 2 {
            zone = CLLocation(latitude: saved[0], longitude: saved[1])
        }
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    /// Demande l'autorisation si besoin, puis démarre la localisation.
    func request() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    /// Oublie la zone gardée pour la prochaine ouverture.
    func forgetZone() {
        UserDefaults.standard.removeObject(forKey: Self.zoneKey)
    }

    /// Assez loin du centre pour changer de zone.
    static func leaves(_ zone: CLLocation?, at position: CLLocation) -> Bool {
        zone.map { $0.distance(from: position) > 1000 } ?? true
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if isAuthorized {
            manager.startUpdatingLocation()
        } else if authorization != .notDetermined {
            // Refusée : plus rien de ce qu'elle avait donné.
            location = nil
            zone = nil
            forgetZone()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        location = last
        lastError = nil
        guard Self.leaves(zone, at: last) else { return }
        zone = last
        UserDefaults.standard.set([last.coordinate.latitude, last.coordinate.longitude], forKey: Self.zoneKey)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        lastError = error.localizedDescription
        Log.warning(.location, "Position introuvable : \(error.localizedDescription)")
    }
}
