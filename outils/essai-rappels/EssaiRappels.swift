import XCTest

/// Les rappels, essayés sur de vraies notifications : le Mac les envoie au simulateur telles que le serveur du site les
/// écrit (mac.py), l'essai reste appuyé dessus et touche « Itinéraire » ou « Agenda », appli fermée, en arrière-plan puis
/// ouverte. Aucun argument d'essai dans l'appli quand le rappel la lance : c'est le chemin d'un vrai iPhone, à deux
/// choses près, la notification ne passe pas par Apple et le site est servi par le Mac (serveur.py).
/// Lancé par outils/essai-rappels/lancer.sh.
final class EssaiRappels: XCTestCase {
    private enum Etat { case fermee, derriere, ouverte }
    private enum Attendu { case carte, calendrier, page }

    private static let ordres = URL(fileURLWithPath: "/tmp/essai-rappels")

    /// Demande au Mac d'agir ou de lire le journal de l'appli (mac.py). Vrai s'il répond oui.
    @discardableResult
    private func auMac(_ ordre: String, delai: TimeInterval = 90) -> Bool {
        let nom = UUID().uuidString
        let demande = Self.ordres.appendingPathComponent(nom + ".ordre")
        let reponse = Self.ordres.appendingPathComponent(nom + ".fait")
        do { try ordre.write(to: demande, atomically: true, encoding: .utf8) } catch {
            XCTFail("Demande au Mac impossible (\(ordre)) : \(error)")
            return false
        }
        let limite = Date().addingTimeInterval(delai)
        while Date() < limite {
            if let r = try? String(contentsOf: reponse, encoding: .utf8) { return r.hasPrefix("oui") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("Le Mac n'a pas répondu : \(ordre)")
        return false
    }

    /// L'arbre d'un écran, dans un fichier relevé avec les captures : ce que l'essai voyait quand il a échoué. Jamais celui
    /// de la page, si long qu'il prend une minute.
    @MainActor
    private func arbre(_ nom: String, _ ecran: XCUIApplication) {
        try? ecran.debugDescription.write(to: Self.ordres.appendingPathComponent("arbre-\(nom).txt"), atomically: true, encoding: .utf8)
    }

    /// Un rappel arrive, l'appli étant dans cet état ; on touche ce bouton (ou la notification elle-même, sans bouton).
    @MainActor
    private func cas(_ nom: String, _ etat: Etat, rappel: String, bouton: String?, attendu: Attendu,
                     absent: String? = nil, arguments: [String] = [], avant: (() -> Void)? = nil) {
        let accueil = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        auMac("fermer")
        if etat != .fermee {
            auMac("repere")
            XCTAssertTrue(auMac("ouvrir " + arguments.joined(separator: " ")), "\(nom) : l'appli ne s'est pas ouverte")
            XCTAssertTrue(auMac("attendre 120 page :", delai: 180), "\(nom) : la page ne s'est pas affichée au lancement")
            Thread.sleep(forTimeInterval: 6)
            if !arguments.isEmpty { auMac("capture \(nom)-avant") }
            if etat == .derriere { XCUIDevice.shared.press(.home) }
        }
        Thread.sleep(forTimeInterval: 2)
        avant?()
        auMac("repere")
        XCTAssertTrue(auMac("rappel \(rappel)"), "\(nom) : la notification n'est pas partie")
        let bandeau = accueil.descendants(matching: .any).matching(identifier: "NotificationShortLookView").firstMatch
        guard bandeau.waitForExistence(timeout: 20) else {
            auMac("capture \(nom)-echec")
            arbre(nom, accueil)
            XCTFail("\(nom) : la notification ne s'est pas affichée")
            return
        }
        if let bouton {
            bandeau.press(forDuration: 1.5)
            let touche = accueil.buttons[bouton].firstMatch
            guard touche.waitForExistence(timeout: 12) else {
                auMac("capture \(nom)-echec")
                arbre(nom, accueil)
                XCTFail("\(nom) : pas de bouton « \(bouton) » sur la notification")
                return
            }
            if let absent { XCTAssertFalse(accueil.buttons[absent].exists, "\(nom) : le bouton « \(absent) » n'a rien à faire là") }
            auMac("capture \(nom)-boutons")
            touche.tap()
        } else {
            bandeau.tap()
        }
        switch attendu {
        case .carte:
            XCTAssertTrue(auMac("attendre 90 carte : ouverte", delai: 150), "\(nom) : la carte ne s'est pas ouverte")
            XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 60), "\(nom) : la carte n'est pas à l'écran")
        case .calendrier:
            XCTAssertTrue(auMac("attendre 120 agenda : fiche d'ajout ouverte", delai: 180), "\(nom) : la fiche de Calendrier ne s'est pas ouverte")
        case .page:
            XCTAssertTrue(auMac("attendre 120 page :", delai: 180), "\(nom) : la page du rendez-vous ne s'est pas affichée")
        }
        // la fiche de Calendrier et Safari s'affichent dans un autre processus d'iOS, plus lent à se remplir
        Thread.sleep(forTimeInterval: attendu == .calendrier ? 15 : 8)
        auMac("capture \(nom)")
    }

    @MainActor
    func testLesRappels() {
        continueAfterFailure = true
        let accueil = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        auMac("repere")
        // sans l'appli ou sans l'accord, rien ne s'essaie : inutile de tenir vingt minutes
        guard auMac("ouvrir -essai autoriser") else {
            XCTFail("L'appli ne s'est pas ouverte")
            return
        }
        let accord = accueil.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Autoriser", "Allow"])).firstMatch
        guard accord.waitForExistence(timeout: 120) else {
            auMac("capture accord-echec")
            arbre("accord", accueil)
            XCTFail("La question d'iOS sur les notifications n'est pas venue")
            return
        }
        accord.tap()
        guard auMac("attendre 120 page :", delai: 180) else {
            auMac("capture accord-echec")
            XCTFail("La page ne s'est pas affichée")
            return
        }

        cas("1-itineraire-fermee", .fermee, rappel: "veille", bouton: "Itinéraire", attendu: .carte)
        cas("2-agenda-fermee", .fermee, rappel: "veille", bouton: "Agenda", attendu: .calendrier)
        cas("3-itineraire-derriere", .derriere, rappel: "jour", bouton: "Itinéraire", attendu: .carte)
        cas("4-agenda-derriere", .derriere, rappel: "jour", bouton: "Agenda", attendu: .calendrier)
        cas("5-itineraire-ouverte", .ouverte, rappel: "jour", bouton: "Itinéraire", attendu: .carte)
        cas("6-agenda-ouverte", .ouverte, rappel: "veille", bouton: "Agenda", attendu: .calendrier)
        // un lieu inconnu : pas d'itinéraire
        cas("7-sans-lieu", .fermee, rappel: "sanslieu", bouton: "Agenda", attendu: .calendrier, absent: "Itinéraire")
        cas("8-touchee-fermee", .fermee, rappel: "jour", bouton: nil, attendu: .page)
        // l'appli quittée sur un autre site : la page du rappel passe devant
        cas("9-autre-site-ouvert", .derriere, rappel: "jour", bouton: nil, attendu: .page, arguments: ["-essai", "ailleurs"])
        // iOS a fermé le moteur des pages pendant que l'appli dormait
        cas("10-moteur-ferme", .derriere, rappel: "jour", bouton: "Agenda", attendu: .calendrier) { [self] in
            auMac("moteur")
            Thread.sleep(forTimeInterval: 3)
        }
    }
}
