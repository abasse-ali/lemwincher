import XCTest
@testable import Lemwincher

/// Durée de l'installation (AltStore, Sideloadly), rappels et nouvelle version.
final class InstallationTests: XCTestCase {
    /// Décembre 2026, heure de Paris.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Fixtures.date(2026, 12, day, hour, minute)
    }

    private var end: Date { date(31, 9) }

    func testExpiryIsReadInTheProfile() {
        let profile = Data([0x30, 0x82, 0x01, 0xFF, 0x00]) + Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Name</key><string>Essai</string>
        <key>ExpirationDate</key><date>2026-12-31T07:58:12Z</date></dict></plist>
        """.utf8) + Data([0xA0, 0x82, 0x00, 0xFF])
        XCTAssertEqual(Signature.expiry(in: profile), ISO8601DateFormatter().date(from: "2026-12-31T07:58:12Z"))
        XCTAssertNil(Signature.expiry(in: Data("rien".utf8)), "profil illisible")
        XCTAssertNil(Signature.expiry(in: Data("<?xml version".utf8)), "profil coupé")
    }

    func testUrgencyAndTimeLeft() {
        XCTAssertEqual(Signature.urgency(end, now: date(24, 9)), .calm)
        XCTAssertEqual(Signature.urgency(end, now: date(29, 9)), .soon)
        XCTAssertEqual(Signature.urgency(end, now: date(31, 4)), .now)
        XCTAssertEqual(Signature.left(end, now: date(24, 9)), "7 jours")
        XCTAssertEqual(Signature.left(end, now: date(30, 8)), "1 jour")
        XCTAssertEqual(Signature.left(end, now: date(31, 3, 30)), "5 h")
        XCTAssertEqual(Signature.left(end, now: date(31, 9, 10)), "1 min")
    }

    func testRemindersComeInTheDaytime() {
        let calendar = Fixtures.paris
        XCTAssertEqual(Signature.daytime(date(30, 14), calendar: calendar), date(30, 14), "en journée : inchangé")
        XCTAssertEqual(Signature.daytime(date(30, 23), calendar: calendar), date(30, 20, 30), "tard le soir : avancé")
        XCTAssertEqual(Signature.daytime(date(30, 5), calendar: calendar), date(29, 20, 30), "la nuit : la veille au soir")
    }

    func testAltStoreRenewsWithoutTellingTheApp() {
        XCTAssertEqual(Signature.situation(end, byAltStore: false, now: date(24, 9)), .until(end), "Sideloadly : date exacte")
        XCTAssertEqual(Signature.situation(end, byAltStore: true, now: date(31, 8)), .atLeast(end))
        XCTAssertEqual(Signature.situation(end, byAltStore: true, now: date(31, 10)), .renewed, "ouverte après sa date")

        let start = date(8, 9)
        XCTAssertEqual(Signature.weekly(from: start, count: 3, now: date(2, 9)), [date(7, 9), date(13, 9), date(19, 9)],
                       "la veille, puis tous les six jours")
        XCTAssertEqual(Signature.weekly(from: start, count: 2, now: date(14, 9)), [date(19, 9), date(25, 9)],
                       "les rappels suivants seulement")
    }

    func testRenewalWords() {
        XCTAssertEqual(Renewal(situation: .until(end), now: date(24, 9)).title, "Installée jusqu'au 31 décembre")
        XCTAssertEqual(Renewal(situation: .until(end), now: date(30, 10)).title, "À renouveler avant \(Signature.day(end))")
        XCTAssertEqual(Renewal(situation: .atLeast(end), now: date(31, 8)).urgency, .soon, "AltStore : jamais en rouge")
        XCTAssertNil(Renewal(situation: .renewed, now: date(31, 10)).end)
        XCTAssertTrue(Renewal(situation: .atLeast(end), now: date(30, 9)).advice.contains("Refresh All"))
    }

    func testReleaseNumberAndNews() {
        let answer = #"{"tag_name":"v60","name":"Lemwincher","body":"3.0.0 : nouveau look (#12)\n\n- Rien d'autre"}"#
        XCTAssertEqual(UpdateWatch.release(in: Data(answer.utf8)), UpdateWatch.Release(number: 60, news: "3.0.0 : nouveau look"))
        XCTAssertEqual(UpdateWatch.release(in: Data(#"{"tag_name":"v61","body":null}"#.utf8)),
                       UpdateWatch.Release(number: 61, news: ""), "version sans notes")
        XCTAssertNil(UpdateWatch.release(in: Data(#"{"message":"Not Found"}"#.utf8)), "aucune version publiée")
    }
}
