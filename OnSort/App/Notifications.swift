import UIKit
import UserNotifications
import os

/// Les notifications passent par Apple (APNs). La page s'abonne comme dans un navigateur (pont.js) ; son adresse
/// d'abonnement est « apns:<environnement>:<jeton> », que api.php reconnaît et sert par Apple au lieu du Web Push.
/// Tant que l'appli n'a pas sa clé chez Apple, le serveur refuse ces adresses : NotificationsApple est à faux dans
/// Info.plist, la page apprend que cet iPhone ne reçoit pas de notifications (pont.js), et rien ici ne sert.
final class Notifications {
    static let partage = Notifications()

    private let cleJeton = "notifications.jeton"
    /// L'adresse d'avant un changement de jeton, que la page signale au serveur (quoi: renouveler).
    private let cleAncien = "notifications.ancien"
    private var enAttente: [([String: Any]) -> Void] = []
    private var minuteur: Timer?

    /// Les essais du simulateur passent par le bac à sable d'Apple, l'App Store et TestFlight par la production.
    private var environnement: String {
        #if DEBUG
        return "developpement"
        #else
        return "production"
        #endif
    }

    private func adresse(_ jeton: String) -> String { "apns:\(environnement):\(jeton)" }

    /// L'état des notifications, dans les mots du navigateur : default, granted ou denied.
    func permission(_ fini: @escaping (String) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { reglages in
            let etat: String
            switch reglages.authorizationStatus {
            case .authorized, .provisional, .ephemeral: etat = "granted"
            case .denied: etat = "denied"
            default: etat = "default"
            }
            DispatchQueue.main.async { fini(etat) }
        }
    }

    /// La page demande l'autorisation : la question d'iOS la première fois, les Réglages si elle a été refusée.
    func autoriser(depuis vue: UIViewController?, _ fini: @escaping (String) -> Void) {
        permission { actuelle in
            if actuelle == "denied" {
                self.proposerReglages(depuis: vue)
                fini("denied")
                return
            }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { accorde, _ in
                DispatchQueue.main.async { fini(accorde ? "granted" : "denied") }
            }
        }
    }

    /// L'abonnement de la page : le jeton connu, ou un jeton demandé à Apple si la page s'abonne.
    func jeton(demander: Bool, _ fini: @escaping ([String: Any]) -> Void) {
        permission { etat in
            guard etat == "granted" else {
                fini(demander ? ["erreur": "Les notifications ne sont pas autorisées."] : [:])
                return
            }
            let defauts = UserDefaults.standard
            if let connu = defauts.string(forKey: self.cleJeton) {
                var reponse: [String: Any] = ["endpoint": self.adresse(connu)]
                if let ancien = defauts.string(forKey: self.cleAncien) { reponse["ancien"] = ancien }
                fini(reponse)
                // Apple peut changer le jeton : on le redemande en silence, le prochain passage de la page suivra
                UIApplication.shared.registerForRemoteNotifications()
                return
            }
            guard demander else { fini([:]); return }
            self.enAttente.append(fini)
            if self.minuteur == nil {
                self.minuteur = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
                    self?.repondre(["erreur": "Apple n’a pas répondu. Réessayez dans un moment."])
                }
            }
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func jetonRecu(_ donnees: Data) {
        Appli.journal.log("jeton d'Apple reçu (\(donnees.count) octets)")
        let jeton = donnees.map { String(format: "%02x", $0) }.joined()
        let defauts = UserDefaults.standard
        if let ancien = defauts.string(forKey: cleJeton), ancien != jeton {
            defauts.set(adresse(ancien), forKey: cleAncien)
        }
        defauts.set(jeton, forKey: cleJeton)
        repondre(["endpoint": adresse(jeton)])
    }

    func jetonRefuse(_ erreur: Error) {
        Appli.journal.error("jeton refusé : \(erreur.localizedDescription, privacy: .public)")
        repondre(["erreur": "L’iPhone n’a pas pu s’abonner aux notifications. Réessayez dans un moment."])
    }

    func renouvellementFait() {
        UserDefaults.standard.removeObject(forKey: cleAncien)
    }

    func oublier() {
        UserDefaults.standard.removeObject(forKey: cleJeton)
        UserDefaults.standard.removeObject(forKey: cleAncien)
        UIApplication.shared.unregisterForRemoteNotifications()
    }

    /// Au lancement, si les notifications sont autorisées : Apple redonne le jeton, peut-être un nouveau.
    func relancerSiAutorise() {
        permission { etat in
            if etat == "granted" { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    // MARK: les boutons d'un rappel

    static let boutonItineraire = "itineraire"
    static let boutonAgenda = "agenda"

    /// Les boutons d'un rappel qui ne parle que d'un rendez-vous. Le serveur nomme la catégorie dans son message
    /// (aps.category) : « rdv » quand le lieu est connu, « rdv-agenda » sinon. Les deux boutons font venir l'appli :
    /// iOS n'ouvre ni une carte ni la fiche de Calendrier depuis une appli restée derrière.
    func poserBoutons() {
        let itineraire = UNNotificationAction(identifier: Self.boutonItineraire, title: "Itinéraire",
                                              options: [.foreground],
                                              icon: UNNotificationActionIcon(systemImageName: "map"))
        let agenda = UNNotificationAction(identifier: Self.boutonAgenda, title: "Agenda",
                                          options: [.foreground],
                                          icon: UNNotificationActionIcon(systemImageName: "calendar.badge.plus"))
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: "rdv", actions: [itineraire, agenda], intentIdentifiers: []),
            UNNotificationCategory(identifier: "rdv-agenda", actions: [agenda], intentIdentifiers: []),
        ])
    }

    /// Une notification touchée, ou l'un de ses boutons. La page s'ouvre sur le rendez-vous (champ url du serveur), comme
    /// dans le navigateur ; « Itinéraire » ouvre ensuite la carte (champ itineraire), « Agenda » la fiche d'ajout de
    /// Calendrier (champ agenda), par le même chemin que le bouton « Agenda » de la fiche.
    func touchee(bouton: String, message: [AnyHashable: Any]) {
        if bouton == UNNotificationDismissActionIdentifier { return }
        let page = message["url"] as? String
        switch bouton {
        case Self.boutonAgenda:
            Appli.journal.log("notification : bouton Agenda")
            Navigation.ouvrir(page ?? "./", puisAgenda: Navigation.rendezVous(message["agenda"] as? String))
        case Self.boutonItineraire:
            Appli.journal.log("notification : bouton Itinéraire")
            if let page = page { Navigation.ouvrir(page) }
            if let carte = Navigation.carte(message["itineraire"] as? String) { Navigation.ouvrirCarte(carte) }
        default:
            if let page = page { Navigation.ouvrir(page) }
        }
    }

    #if DEBUG
    /// Essais du simulateur : « agenda:<identifiant> » ou « itineraire:<identifiant> », comme si ce bouton d'un rappel
    /// venait d'être touché. Absent des versions envoyées à Apple.
    func essaiBouton(_ consigne: String) {
        let morceaux = consigne.split(separator: ":", maxSplits: 1).map(String.init)
        guard morceaux.count == 2,
              morceaux[1].range(of: "^[a-z0-9-]{1,80}$", options: .regularExpression) != nil else { return }
        let id = morceaux[1]
        touchee(bouton: morceaux[0], message: [
            "url": "./?e=" + id,
            "agenda": "flux.php?id=" + id,
            "itineraire": "https://www.google.com/maps/search/?api=1&query=%C3%89cully",
        ])
    }
    #endif

    private func repondre(_ reponse: [String: Any]) {
        minuteur?.invalidate()
        minuteur = nil
        let attente = enAttente
        enAttente = []
        attente.forEach { $0(reponse) }
    }

    private func proposerReglages(depuis vue: UIViewController?) {
        guard let vue = vue else { return }
        let alerte = UIAlertController(
            title: "Notifications coupées",
            message: "Pour recevoir les rappels, autorisez les notifications d’On sort dans les Réglages de l’iPhone.",
            preferredStyle: .alert)
        alerte.addAction(UIAlertAction(title: "Plus tard", style: .cancel))
        alerte.addAction(UIAlertAction(title: "Ouvrir les Réglages", style: .default) { _ in
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        VueAgenda.presenterDessus(alerte, depuis: vue)
    }
}
