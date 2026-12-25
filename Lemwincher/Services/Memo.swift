import Foundation

/// Garde le résultat d'une lecture de texte refaite sans cesse pour les mêmes magasins (enseigne, horaires).
final class Memo<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Value] = [:]

    func value(for key: String, _ make: () -> Value) -> Value {
        if let known = lock.withLock({ values[key] }) { return known }
        let made = make()
        insert(made, for: key)
        return made
    }

    func contains(_ key: String) -> Bool {
        lock.withLock { values[key] != nil }
    }

    func insert(_ value: Value, for key: String) {
        lock.withLock {
            if values.count > 3000 { values.removeAll() }
            values[key] = value
        }
    }
}
