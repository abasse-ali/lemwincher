import Combine
import SwiftUI
import UIKit
import WebKit

/// Essai provisoire (branche lab, jamais publié) : lire un rayon quand l'app est en arrière-plan, et prévenir.
@MainActor
enum EssaiFond {
    private static var lines: [String] = []
    private static var started = false
    private static var bag: AnyCancellable?

    static var mode: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-essai-fond"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Au lancement : la permission, et la lecture tout de suite en mode « ouverte ».
    static func prepare() {
        guard let mode else { return }
        Task {
            await Notifier.requestPermission()
            if mode.contains("ouverte") {
                try? await Task.sleep(for: .seconds(4))
                start()
            }
        }
    }

    static func start() {
        guard let mode, !started else { return }
        started = true
        let extra = ExtraTime("essai")
        let begin = Date()
        func say(_ text: String) {
            lines.append(String(format: "%5.1f s  ", Date().timeIntervalSince(begin)) + text)
            guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return }
            let folder = URL(fileURLWithPath: home).appendingPathComponent("lemwincher-screenshots")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("essai-\(mode).txt"), atomically: true, encoding: .utf8)
        }
        Task {
            let left = UIApplication.shared.backgroundTimeRemaining
            say("mode \(mode), état \(UIApplication.shared.applicationState.rawValue) (0 ouverte, 2 fermée), temps laissé \(left > 9999 ? "sans limite" : String(Int(left)) + " s")")
            let session = CaptureSession(viewport: CGRect(x: 0, y: 0, width: 390, height: 844), siteStore: nil)
            if !mode.contains("sans-fenetre") { session.attachBehindInterface() }
            say("dans une fenêtre : \(session.webView.window != nil)")
            bag = session.$count.removeDuplicates().sink { say("\($0) produits") }
            let beat = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    say("l'app tourne, progression de la page \(Int(session.webView.estimatedProgress * 100)) %")
                }
            }
            let url = mode.hasPrefix("aldi") ? URL(string: "https://www.aldi.fr/recherche.html?query=oeufs")! : page
            let json = await session.capture(url: url, until: Date().addingTimeInterval(25))
            beat.cancel()
            let items = DriveCaptureParser.parse(json)
            say("fini : \(items.count) produits rendus ; premier : \(items.first.map { "\($0)" }?.prefix(200) ?? "aucun")")
            let state = "JSON.stringify({visible: document.visibilityState, titre: document.title, compteurs: window.__c || null, hauteur: document.body ? document.body.scrollHeight : 0})"
            let info = await withCheckedContinuation { (done: CheckedContinuation<String, Never>) in
                session.webView.evaluateJavaScript(state) { value, error in
                    done.resume(returning: value as? String ?? error?.localizedDescription ?? "rien")
                }
            }
            say("page : \(info)")
            Notifier.notify(title: "Essai app fermée", body: "\(items.count) produits lus", id: "essai-fond")
            say("notification envoyée")
            session.detachFromInterface()
            extra.end()
        }
    }

    /// 12 produits au départ, 18 de plus quand la page défile, 30 de plus quand la fin de la liste arrive à l'écran.
    private static var page: URL {
        let html = """
        <!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <title>Rayon d'essai</title><style>li{height:220px;list-style:none}</style></head>
        <body><ul id="g"></ul><div id="fin" style="height:50px"></div><script>
        var n = 0, c = { minuteur: 0, dessin: 0, defilement: 0, arrivee: 0 }; window.__c = c;
        function add(k) {
          for (var i = 0; i < k && n < 60; i++) {
            n++;
            var l = document.createElement('li'); l.className = 'product-tile';
            l.innerHTML = '<span class="product-name">Lait essai numero ' + n + '</span> <span class="price">' +
              (1 + n / 100).toFixed(2).replace('.', ',') + ' €</span>';
            document.getElementById('g').appendChild(l);
          }
        }
        add(12);
        setInterval(function () { c.minuteur++; }, 100);
        (function f() { c.dessin++; requestAnimationFrame(f); })();
        addEventListener('scroll', function () {
          c.defilement++;
          if (n < 30 && innerHeight + scrollY > document.body.scrollHeight - 400) add(6);
        });
        new IntersectionObserver(function (e) {
          c.arrivee++;
          if (n >= 30 && e[0].isIntersecting) add(6);
        }).observe(document.getElementById('fin'));
        </script></body></html>
        """
        return URL(string: "data:text/html;charset=utf-8;base64," + Data(html.utf8).base64EncodedString())!
    }
}
