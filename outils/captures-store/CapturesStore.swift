import XCTest

/// Les écrans de l'appli pour les captures de l'App Store, pris dans un iPhone 6,9 pouces simulé : l'accueil, l'agenda,
/// des fiches, les lieux, les résultats, un vrai rappel sur l'écran verrouillé, le widget posé sur l'écran d'accueil.
/// L'iPhone est mis au jour choisi (JOUR, dans lancer.sh) ; les rendez-vous sont ceux de l'agenda en ligne, et la page
/// n'a plus ses mentions de la bêta (serveur.py). Le Mac fait le reste : ouvrir l'appli, envoyer le rappel, avancer
/// l'horloge, prendre la capture (mac.py, commun avec l'essai des rappels).
/// Lancé par outils/captures-store/lancer.sh.
final class CapturesStore: XCTestCase {
    private static let ordres = URL(fileURLWithPath: "/tmp/essai-rappels")
    private static let reglages = ordres.appendingPathComponent("reglages.json")

    @MainActor private lazy var accueil = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    @MainActor private lazy var appli = XCUIApplication(bundleIdentifier: "fr.caluireetsortir.app")

    /// Ce que lancer.sh a choisi : le matin et le soir du jour montré (horloge du Mac, puis barre d'état), le rendez-vous
    /// de la fiche, les spectacles montrés avec leur photo, les cloches posées.
    private struct Choix: Decodable {
        let matin: String
        let soir: String
        let fiche: String
        let concert: String
        let cloches: String
    }

    /// Demande au Mac d'agir ou de lire le journal de l'appli (mac.py). Vrai s'il répond oui. Le temps se compte à la
    /// durée de marche de la machine : l'horloge change en route.
    @discardableResult
    private func auMac(_ ordre: String, delai: TimeInterval = 90) -> Bool {
        let nom = UUID().uuidString
        let demande = Self.ordres.appendingPathComponent(nom + ".ordre")
        let reponse = Self.ordres.appendingPathComponent(nom + ".fait")
        do { try ordre.write(to: demande, atomically: true, encoding: .utf8) } catch {
            XCTFail("Demande au Mac impossible (\(ordre)) : \(error)")
            return false
        }
        let limite = ProcessInfo.processInfo.systemUptime + delai
        while ProcessInfo.processInfo.systemUptime < limite {
            if let r = try? String(contentsOf: reponse, encoding: .utf8) { return r.hasPrefix("oui") }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("Le Mac n'a pas répondu : \(ordre)")
        return false
    }

    /// L'arbre d'un écran d'iOS (jamais celui de la page, trop long) et sa photo, pour comprendre un échec.
    @MainActor
    private func etape(_ nom: String) {
        try? accueil.debugDescription.write(to: Self.ordres.appendingPathComponent("arbre-\(nom).txt"), atomically: true, encoding: .utf8)
        auMac("capture etape-\(nom)")
    }

    /// Une adresse de l'appli, avec les réglages d'une personne (thèmes, cloches), puis un geste s'il en faut un.
    @MainActor
    private func ecran(_ nom: String, _ suite: String, themes: String = "", mode: String = "seulement", cloches: String = "",
                       pause: TimeInterval = 9, geste: (@MainActor () -> Void)? = nil) {
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        let requete = "themes=\(enc(themes))&mode=\(mode)&rappels=\(enc(cloches))&suite=\(enc(suite))"
        auMac("fermer")
        auMac("repere")
        XCTAssertTrue(auMac("ouvrir -adresse /_regler?" + requete), "\(nom) : l'appli ne s'est pas ouverte")
        XCTAssertTrue(auMac("attendre 150 \"titre\":\"Caluire-et-Sortir\"", delai: 200), "\(nom) : la page ne s'est pas affichée")
        Thread.sleep(forTimeInterval: pause)
        geste?()
        auMac("capture \(nom)")
    }

    /// Le premier élément touchable dont le nom est l'un de ceux-là (iOS change ses mots d'une version à l'autre).
    @MainActor
    private func premier(_ requete: XCUIElementQuery, _ noms: [String], attente: TimeInterval = 12) -> XCUIElement? {
        let limite = ProcessInfo.processInfo.systemUptime + attente
        repeat {
            for nom in noms {
                let trouves = requete.matching(NSPredicate(format: "label CONTAINS[c] %@", nom))
                for i in 0..<min(trouves.count, 8) {
                    let e = trouves.element(boundBy: i)
                    if e.exists && e.isHittable { return e }
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while ProcessInfo.processInfo.systemUptime < limite
        return nil
    }

    /// Le widget posé sur l'écran d'accueil, comme avec un doigt : appui long sur le fond, « Modifier », « Ajouter un
    /// widget », le nom de l'appli, la grande taille.
    @MainActor
    private func widget() {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        // sur un Mac chargé, iOS sort du mode « Modifier » avant qu'on touche le bouton : on recommence
        var choix: XCUIElement?
        for _ in 0..<3 where choix == nil {
            accueil.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 2.5)
            guard let modifier = premier(accueil.buttons, ["Modifier", "Edit"], attente: 6) else { continue }
            modifier.tap()
            Thread.sleep(forTimeInterval: 1.5)
            choix = premier(accueil.descendants(matching: .any), ["Ajouter un widget", "Ajouter le widget", "Add Widget"], attente: 6)
        }
        guard let ajouter = choix else {
            etape("widget-1")
            XCTFail("widget : pas de choix « Ajouter un widget »")
            return
        }
        ajouter.tap()
        Thread.sleep(forTimeInterval: 5)
        etape("widget-3")
        let recherche = accueil.searchFields.firstMatch
        if recherche.waitForExistence(timeout: 15) {
            recherche.tap()
            Thread.sleep(forTimeInterval: 1)
            recherche.typeText("Caluire")
            Thread.sleep(forTimeInterval: 4)
        }
        etape("widget-4")
        let resultats = accueil.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Caluire-et-Sortir'"))
        var ouvert = false
        for i in 0..<min(resultats.count, 12) where !ouvert {
            let e = resultats.element(boundBy: i)
            if e.exists && e.isHittable && e.elementType != .searchField {
                e.tap()
                ouvert = true
            }
        }
        Thread.sleep(forTimeInterval: 4)
        etape("widget-5")
        accueil.swipeLeft()
        Thread.sleep(forTimeInterval: 1.5)
        accueil.swipeLeft()
        Thread.sleep(forTimeInterval: 2.5)
        etape("widget-6")
        guard let poser = premier(accueil.buttons, ["Ajouter le widget", "Ajouter un widget", "Add Widget"]) else {
            XCTFail("widget : pas de bouton pour le poser")
            return
        }
        poser.tap()
        Thread.sleep(forTimeInterval: 4)
        // les widgets d'Apple (Plans, Calendrier) laissent la place : les icônes remontent sous celui de l'appli
        for _ in 0..<3 {
            guard let autre = accueil.icons.allElementsBoundByIndex.first(where: { ($0.value as? String)?.hasPrefix("Widget") == true && !$0.label.contains("Caluire") }),
                  autre.buttons["DeleteButton"].firstMatch.exists else { break }
            autre.buttons["DeleteButton"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
            guard let oui = premier(accueil.buttons, ["Supprimer", "Retirer", "Delete", "Remove"], attente: 6) else { break }
            oui.tap()
            Thread.sleep(forTimeInterval: 2.5)
        }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 15)
        auMac("capture 6-widget")
        etape("widget-7")
    }

    /// Le rappel de la veille sur l'écran verrouillé, à l'heure où il part, puis ses boutons. Une fois verrouillé, l'écran
    /// s'assombrit (écran toujours allumé) et le rappel ne le rallume pas dans le simulateur : le bouton latéral s'en charge.
    @MainActor
    private func rappel(_ choix: Choix) {
        let lateral = NSSelectorFromString("pressLockButton")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        // verrouillé, rallumé, déverrouillé : les notifications d'iOS déjà reçues (« Prêt pour Apple Intelligence ») passent à
        // l'historique et ne se montrent plus sur l'écran verrouillé
        XCUIDevice.shared.perform(lateral)
        Thread.sleep(forTimeInterval: 3)
        XCUIDevice.shared.perform(lateral)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        XCUIDevice.shared.perform(lateral)
        Thread.sleep(forTimeInterval: 4)
        // l'horloge en dernier : l'écran doit encore dire 18:00 quand la photo se prend
        XCTAssertTrue(auMac("horloge \(choix.soir)"), "l'horloge du Mac n'a pas bougé")
        XCTAssertTrue(auMac("rappel veille"), "le rappel n'est pas parti")
        XCUIDevice.shared.perform(lateral)
        Thread.sleep(forTimeInterval: 1.5)
        auMac("capture 2-rappel")
        etape("rappel")
        // au cas où l'appui l'aurait éteint au lieu de le rallumer : la même chose, un appui plus tard
        XCUIDevice.shared.perform(lateral)
        Thread.sleep(forTimeInterval: 2)
        auMac("capture 2-rappel-bis")
        XCUIDevice.shared.perform(lateral)
        Thread.sleep(forTimeInterval: 2)
        let bandeau = accueil.descendants(matching: .any).matching(identifier: "NotificationShortLookView").firstMatch
        guard bandeau.waitForExistence(timeout: 10) else { XCTFail("rappel : pas de notification à l'écran"); return }
        bandeau.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.5)
        Thread.sleep(forTimeInterval: 2)
        auMac("capture 2-rappel-boutons")
    }

    @MainActor
    func testLesCaptures() throws {
        continueAfterFailure = true
        let choix = try JSONDecoder().decode(Choix.self, from: Data(contentsOf: Self.reglages))
        auMac("repere")
        // l'accord d'iOS pour les notifications, sans lui pas de rappel
        XCTAssertTrue(auMac("ouvrir -essai autoriser"), "L'appli ne s'est pas ouverte")
        if let accord = premier(accueil.alerts.buttons, ["Autoriser", "Allow"], attente: 240) {
            accord.tap()
        } else {
            etape("accord")
            XCTFail("La question d'iOS sur les notifications n'est pas venue")
        }
        auMac("attendre 150 page :", delai: 200)

        XCTAssertTrue(auMac("horloge \(choix.matin)"), "l'horloge du Mac n'a pas bougé")
        Thread.sleep(forTimeInterval: 2)
        ecran("1-accueil", "/", cloches: choix.cloches)
        // la carte à la une en entier, entre l'en-tête et les onglets
        ecran("1-accueil-carte", "/", cloches: choix.cloches) { [self] in
            let depart = appli.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let arrivee = appli.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.60))
            depart.press(forDuration: 0.05, thenDragTo: arrivee, withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 3)
        }
        ecran("3-fiche", "/?e=" + choix.fiche, cloches: choix.cloches)
        // un ou plusieurs spectacles : 3-fiche-concert, 3-fiche-concert-2...
        for (rang, spectacle) in choix.concert.split(separator: ",").enumerated() {
            ecran(rang == 0 ? "3-fiche-concert" : "3-fiche-concert-\(rang + 1)", "/?e=" + spectacle,
                  cloches: choix.cloches + "," + spectacle)
        }
        ecran("4-agenda", "/?onglet=agenda", themes: "sport,culture", cloches: choix.cloches)
        ecran("5-lieux", "/?onglet=lieux", cloches: choix.cloches)
        ecran("9-resultats", "/?onglet=resultats", cloches: choix.cloches)
        widget()
        rappel(choix)
    }
}
