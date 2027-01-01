import XCTest

/// « On sort » essayée au doigt dans l'iPhone simulé, par l'outil d'essai d'Apple (outils/au-doigt/lancer.sh) : ce qu'une ouverture par la ligne de
/// commande (outils/simulateur.sh) ne montre pas.
///   - testVilles : l'appli tout juste installée, les villes se choisissent au toucher, l'accueil s'ouvre sur elles, puis l'agenda, la fiche d'un
///     rendez-vous et les lieux ;
///   - testWidget, après lui : le widget, posé sur l'écran d'accueil comme le fait une personne, va lire lui-même les rendez-vous en ligne, et ne
///     montre que ceux des villes choisies dans l'appli, qu'elle lui a dites ; en toucher un l'ouvre dans l'appli ;
///   - testImage : le widget posé, au jour choisi, pour les images de l'App Store (outils/captures.py). Rien n'y est vérifié d'autre.
/// Les photos et l'arbre des écrans d'iOS vont dans DOSSIER, sur le Mac : un iPhone simulé y écrit comme un programme ordinaire.
final class AuDoigt: XCTestCase {
    private static let dossier = URL(fileURLWithPath: "/tmp/on-sort-au-doigt")

    @MainActor private lazy var accueil = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    @MainActor private lazy var appli = XCUIApplication(bundleIdentifier: "fr.onsorta.app")

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: Self.dossier, withIntermediateDirectories: true)
    }

    // MARK: de quoi regarder et toucher

    @MainActor
    private func photo(_ nom: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.dossier.appendingPathComponent(nom + ".png"))
    }

    /// L'arbre d'un écran d'iOS et sa photo, pour comprendre un échec. (Jamais celui de la page, trop long.)
    @MainActor
    private func etape(_ nom: String) {
        try? accueil.debugDescription.write(to: Self.dossier.appendingPathComponent("arbre-\(nom).txt"), atomically: true, encoding: .utf8)
        photo("etape-" + nom)
    }

    /// Ce que la page dit au lecteur d'écran : le premier élément dont le nom commence ainsi. Un bouton que l'on coche est un « switch » pour iOS.
    @MainActor
    private func dansLaPage(_ debut: String) -> XCUIElement {
        appli.webViews.firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", debut)).firstMatch
    }

    /// Le premier élément touchable dont le nom contient l'un de ceux-là (iOS change ses mots d'une version à l'autre).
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

    // MARK: l'appli

    @MainActor
    func testVilles() {
        appli.launch()
        let ecully = dansLaPage("Écully"), rillieux = dansLaPage("Rillieux-la-Pape")
        guard ecully.waitForExistence(timeout: 150) else {
            photo("echec-villes")
            return XCTFail("le choix des villes ne s'ouvre pas au premier lancement")
        }
        // une ville se dit par son nom entier ; « Caluire-et-Sortir », elle, peut s'y lire : c'est l'appli de ceux qui la cherchent
        XCTAssertFalse(dansLaPage("Caluire-et-Cuire").exists, "Caluire est proposée : elle a son appli à elle")
        Thread.sleep(forTimeInterval: 2)
        ecully.tap()
        Thread.sleep(forTimeInterval: 1.5)
        // Rillieux est plus bas, en partie sous le bouton « Ouvrir Écully » : la liste glisse d'abord, comme sous un doigt
        appli.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        photo("1-liste-descendue")
        rillieux.tap()
        let ouvrir = dansLaPage("Ouvrir mes 2 villes")
        let deux = ouvrir.waitForExistence(timeout: 15)
        if !deux { photo("echec-deux-villes") }
        XCTAssertTrue(deux, "deux villes touchées ne sont pas choisies")
        Thread.sleep(forTimeInterval: 1)
        photo("1-villes-choisies")
        ouvrir.tap()

        let agenda = appli.webViews.links["Agenda"].firstMatch
        XCTAssertTrue(agenda.waitForExistence(timeout: 60), "l'accueil ne s'ouvre pas sur les villes choisies")
        Thread.sleep(forTimeInterval: 5)
        photo("2-accueil")
        agenda.tap()
        Thread.sleep(forTimeInterval: 3)
        photo("3-agenda")
        // une ligne de l'agenda, touchée là où elle est : sa fiche monte. Selon le jour, un titre ou un vide se trouve sous le doigt : on touche
        // un peu plus bas, comme une personne
        let fermer = dansLaPage("Fermer")
        for hauteur in [0.56, 0.64, 0.5, 0.72] where !fermer.exists {
            appli.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: hauteur)).tap()
            _ = fermer.waitForExistence(timeout: 8)
        }
        XCTAssertTrue(fermer.exists, "la fiche d'un rendez-vous ne s'ouvre pas")
        Thread.sleep(forTimeInterval: 2)
        photo("4-fiche")
        fermer.tap()
        Thread.sleep(forTimeInterval: 1.5)
        appli.webViews.links["Lieux"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 5)
        photo("5-lieux")
    }

    // MARK: le widget

    /// Posé sur l'écran d'accueil comme avec un doigt : appui long sur le fond, « Modifier », « Ajouter un widget », le nom de l'appli, la grande
    /// taille. Les widgets d'Apple s'en vont. Faux si un pas manque : ses photos et ses arbres le disent.
    @MainActor
    private func poser() -> Bool {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        // sur un Mac chargé, iOS sort du mode « Modifier » avant qu'on touche le bouton : on recommence
        var choix: XCUIElement?
        for _ in 0..<4 where choix == nil {
            accueil.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 2.5)
            guard let modifier = premier(accueil.buttons, ["Modifier", "Edit"], attente: 6) else { continue }
            modifier.tap()
            Thread.sleep(forTimeInterval: 1.5)
            choix = premier(accueil.descendants(matching: .any), ["Ajouter un widget", "Ajouter le widget", "Add Widget"], attente: 6)
        }
        guard let ajouter = choix else { etape("widget-1"); return false }
        ajouter.tap()
        Thread.sleep(forTimeInterval: 5)
        let recherche = accueil.searchFields.firstMatch
        guard recherche.waitForExistence(timeout: 20) else { etape("widget-2"); return false }
        recherche.tap()
        Thread.sleep(forTimeInterval: 1)
        recherche.typeText("On sort")
        Thread.sleep(forTimeInterval: 4)
        etape("widget-3")
        let trouves = accueil.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'On sort'"))
        var ouvert = false
        for i in 0..<min(trouves.count, 12) where !ouvert {
            let e = trouves.element(boundBy: i)
            if e.exists && e.isHittable && e.elementType != .searchField { e.tap(); ouvert = true }
        }
        Thread.sleep(forTimeInterval: 4)
        accueil.swipeLeft()
        Thread.sleep(forTimeInterval: 1.5)
        accueil.swipeLeft()
        Thread.sleep(forTimeInterval: 2.5)
        etape("widget-4")
        guard let mettre = premier(accueil.buttons, ["Ajouter le widget", "Ajouter un widget", "Add Widget"]) else { return false }
        mettre.tap()
        Thread.sleep(forTimeInterval: 4)
        for _ in 0..<3 {
            // cherché par son nom, et non dans la liste des icônes : elle change pendant qu'un widget s'en va
            let autre = accueil.icons.matching(NSPredicate(format: "NOT (label CONTAINS 'On sort') AND value BEGINSWITH 'Widget'")).firstMatch
            let moins = autre.buttons["DeleteButton"].firstMatch
            guard autre.waitForExistence(timeout: 3), moins.waitForExistence(timeout: 3) else { break }
            moins.tap()
            Thread.sleep(forTimeInterval: 1)
            guard let oui = premier(accueil.buttons, ["Supprimer", "Retirer", "Delete", "Remove"], attente: 6) else { break }
            oui.tap()
            Thread.sleep(forTimeInterval: 2.5)
        }
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 15)
        return true
    }

    /// Le widget tel qu'iOS le décrit : chaque ligne est un bouton, « 18h, Marché nocturne, Rillieux, Place Maréchal Foch ».
    @MainActor
    private func lignes() -> [String] {
        let pose = accueil.icons.matching(NSPredicate(format: "label CONTAINS 'On sort' AND value BEGINSWITH 'Widget'")).firstMatch
        guard pose.waitForExistence(timeout: 20) else { return [] }
        return pose.buttons.allElementsBoundByIndex.map(\.label)
    }

    @MainActor
    func testWidget() {
        XCTAssertTrue(poser(), "le widget ne se pose pas sur l'écran d'accueil")
        photo("6-widget")
        etape("widget-5")
        let lues = lignes()
        try? lues.joined(separator: "\n").write(to: Self.dossier.appendingPathComponent("widget-lignes.txt"), atomically: true, encoding: .utf8)
        guard let tete = lues.first, ["Aujourd’hui", "Ce soir", "Demain"].contains(where: tete.hasPrefix) else {
            return XCTFail("le widget posé ne dit pas son jour : \(lues)")
        }
        // les villes choisies au doigt dans l'appli lui sont arrivées : chaque ligne en nomme une, et rien d'autre qu'elles
        let rendezVous = lues.dropFirst().filter { $0.contains(",") }
        XCTAssertFalse(rendezVous.isEmpty, "le widget posé ne montre aucun rendez-vous : \(lues)")
        for ligne in rendezVous { XCTAssertTrue(ligne.contains("Écully") || ligne.contains("Rillieux"), "une ligne d'une autre ville, ou sans la sienne : \(ligne)") }

        // en toucher un : l'appli s'ouvre sur lui
        guard let premierRdv = rendezVous.first else { return }
        accueil.buttons[premierRdv].firstMatch.tap()
        XCTAssertTrue(appli.wait(for: .runningForeground, timeout: 60), "toucher un rendez-vous du widget n'ouvre pas l'appli")
        let titre = premierRdv.components(separatedBy: ", ").dropFirst().first ?? ""
        let fermer = dansLaPage("Fermer")
        XCTAssertTrue(fermer.waitForExistence(timeout: 90), "l'appli s'ouvre, mais pas sur le rendez-vous touché (\(titre))")
        Thread.sleep(forTimeInterval: 3)
        photo("7-rendez-vous-du-widget")
    }

    @MainActor
    func testImage() {
        XCTAssertTrue(poser(), "le widget ne se pose pas sur l'écran d'accueil")
        photo("6-widget")
        etape("widget-5")
    }
}
