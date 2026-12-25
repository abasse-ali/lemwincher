import Foundation
import Observation

/// Un chargement que plusieurs écrans peuvent demander : fait une seule fois, et mené au bout même si l'écran
/// qui l'a demandé se ferme. Pour une autre zone, le nouveau remplace l'ancien.
@Observable
final class SharedLoad {
    private(set) var isRunning = false
    @ObservationIgnored private var current: (key: String, task: Task<Void, Never>)?

    @MainActor
    func run(_ key: String, _ work: @escaping @MainActor () async -> Void) async {
        if let current, current.key == key {
            await current.task.value
            return
        }
        current?.task.cancel()
        let task = Task { await work() }
        current = (key, task)
        isRunning = true
        await task.value
        // Remplacé entre-temps : c'est le nouveau qui est en cours.
        guard current?.task == task else { return }
        current = nil
        isRunning = false
    }
}
