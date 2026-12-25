import XCTest
@testable import Lemwincher

/// Vérifications faites app fermée, et notifications qui en sortent.
final class AwayCheckTests: XCTestCase {
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Fixtures.date(2026, 12, day, hour, minute)
    }

    func testNightNewsWaitForTheMorning() {
        let calendar = Fixtures.paris
        XCTAssertNil(Notifier.morning(after: date(24, 14), calendar: calendar), "en journée : tout de suite")
        XCTAssertNil(Notifier.morning(after: date(24, 8), calendar: calendar))
        XCTAssertNil(Notifier.morning(after: date(24, 21, 59), calendar: calendar))
        XCTAssertEqual(Notifier.morning(after: date(24, 22), calendar: calendar), date(25, 8), "le soir : demain matin")
        XCTAssertEqual(Notifier.morning(after: date(25, 3, 20), calendar: calendar), date(25, 8), "la nuit : ce matin")
    }

    func testANotificationOpensItsTab() {
        XCTAssertEqual(Notifier.tab(for: "suivi"), .compare)
        XCTAssertEqual(Notifier.tab(for: "rayon-0A1B"), .compare)
        XCTAssertEqual(Notifier.tab(for: "rappel-2026-12-0042"), .compare)
        XCTAssertEqual(Notifier.tab(for: "budget-80"), .budget)
        XCTAssertEqual(Notifier.tab(for: "cuisine-0A1B"), .recipes)
        XCTAssertEqual(Notifier.tab(for: "version"), .stores)
        XCTAssertEqual(Notifier.tab(for: "signature-semaine-1"), .stores)
        XCTAssertNil(Notifier.tab(for: "essai"))
    }

    func testSeveralDropsMakeOneNotification() {
        XCTAssertNil(WatchEvaluator.notification(for: []))
        let one = WatchEvaluator.notification(for: ["Lait : 0,95 € chez Lidl."])
        XCTAssertEqual(one?.title, "Baisse de prix")
        XCTAssertEqual(one?.body, "Lait : 0,95 € chez Lidl.")
        let five = WatchEvaluator.notification(for: ["a", "b", "c", "d", "e"])
        XCTAssertEqual(five?.title, "5 baisses de prix")
        XCTAssertEqual(five?.body, "a\nb\nc\nd")
    }

    /// Les tâches demandées à iOS sont refusées si elles ne sont pas déclarées dans Info.plist.
    func testTasksAreDeclared() {
        let info = Bundle.main.infoDictionary
        let declared = info?["BGTaskSchedulerPermittedIdentifiers"] as? [String]
        XCTAssertEqual(Set(declared ?? []), [AwayCheck.shortTask, AwayCheck.longTask])
        XCTAssertEqual(Set(info?["UIBackgroundModes"] as? [String] ?? []), ["fetch", "processing"])
    }

    @MainActor
    func testWorkStopsWhenItsTimeIsUp() async {
        let done = await AwayCheck.within(5) { 3 }
        XCTAssertEqual(done, 3)

        let start = Date()
        let late = await AwayCheck.within(0.2) {
            try? await Task.sleep(for: .seconds(30))
            return Task.isCancelled ? -1 : 1
        }
        XCTAssertEqual(late, -1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    /// Même arrêté au milieu de l'ouverture d'une page, le navigateur invisible rend la main.
    @MainActor
    func testReadingAPageStopsWithItsTask() async {
        let session = CaptureSession(viewport: CGRect(x: 0, y: 0, width: 390, height: 844))
        let start = Date()
        let count = await AwayCheck.within(1) {
            // Une adresse qui ne répond jamais (réservée aux exemples).
            let json = await session.capture(url: URL(string: "https://192.0.2.1/rayon")!, until: Date().addingTimeInterval(25))
            return DriveCaptureParser.parse(json).count
        }
        XCTAssertEqual(count, 0)
        XCTAssertLessThan(Date().timeIntervalSince(start), 15)
    }
}
