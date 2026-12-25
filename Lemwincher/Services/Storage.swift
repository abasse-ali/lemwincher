import Foundation

/// Le fichier des données (Documents de l'app) et sa copie de secours, refaite une fois par jour.
struct Storage {
    enum Reading {
        /// `repaired` : le fichier était abîmé, les données viennent de la copie.
        case found(PersistedState, repaired: Bool)
        /// Rien d'enregistré : première ouverture.
        case nothing
        /// Le fichier est là mais l'iPhone ne le donne pas (verrouillé…) : ne rien écrire par-dessus.
        case unavailable
    }

    static let documents = Storage(folder: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0])

    let folder: URL
    var file: URL { folder.appendingPathComponent("lemwincher.json") }
    var copy: URL { folder.appendingPathComponent("lemwincher-copie.json") }
    /// Le fichier abîmé est mis de côté, jamais effacé.
    var damaged: URL { folder.appendingPathComponent("lemwincher-abime.json") }

    func read(now: Date = Date()) -> Reading {
        let files = FileManager.default
        guard files.fileExists(atPath: file.path) else {
            return decoded(at: copy).map { .found($0, repaired: true) } ?? .nothing
        }
        guard let data = try? Data(contentsOf: file) else { return .unavailable }
        if let state = Self.decode(data) {
            keepCopy(of: data, now: now)
            return .found(state, repaired: false)
        }
        try? files.removeItem(at: damaged)
        try? files.copyItem(at: file, to: damaged)
        return decoded(at: copy).map { .found($0, repaired: true) } ?? .nothing
    }

    func write(_ state: PersistedState) throws {
        try JSONEncoder().encode(state).write(to: file, options: .atomic)
    }

    private func keepCopy(of data: Data, now: Date) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: copy.path)
        if let written = attributes?[.modificationDate] as? Date, abs(now.timeIntervalSince(written)) < 20 * 3600 { return }
        try? data.write(to: copy, options: .atomic)
    }

    private func decoded(at url: URL) -> PersistedState? {
        (try? Data(contentsOf: url)).flatMap(Self.decode)
    }

    private static func decode(_ data: Data) -> PersistedState? {
        try? JSONDecoder().decode(PersistedState.self, from: data)
    }
}
