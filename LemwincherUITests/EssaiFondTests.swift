import XCTest

/// Essai provisoire (branche lab, jamais publié).
final class EssaiFondTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func testFond() {
        continueAfterFailure = true
        for mode in ["aldi-ouverte", "aldi-fond", "aldi-fond-sans-fenetre", "essai-ouverte", "essai-fond"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uitest", "-essai-fond", mode]
            app.launch()
            for label in ["Allow", "Autoriser"] {
                let button = springboard.buttons[label].firstMatch
                if button.waitForExistence(timeout: mode == "aldi-ouverte" ? 15 : 1) { button.tap(); break }
            }
            sleep(6)
            if mode.contains("fond") { XCUIDevice.shared.press(.home) }
            let banner = springboard.otherElements["NotificationShortLookView"].firstMatch
            let seen = banner.waitForExistence(timeout: 50)
            print("ESSAI \(mode) : notification vue = \(seen)")
            photo("essai-\(mode)")
            sleep(6)
            app.terminate()
        }
    }

    private func photo(_ name: String) {
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return }
        let folder = URL(fileURLWithPath: home).appendingPathComponent("lemwincher-screenshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
