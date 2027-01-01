import UIKit
import os

/// Les adresses que l'appli ouvre chez elle : celles de son dossier, onsorta.fr/appli, et rien d'autre. Le reste du site
/// (les mentions légales, l'accueil des navigateurs, qui a une ville de plus) s'ouvre dans Safari, par-dessus.
enum Navigation {
    static let racine = URL(string: "https://onsorta.fr/appli/")!
    /// (le même que WKAppBoundDomains, dans Info.plist : une page d'un autre hôte ne s'ouvrirait pas dans l'appli)
    static let hotes: Set<String> = ["onsorta.fr"]

    /// L'écran de la page, quand il existe ; sinon l'adresse attend qu'il soit prêt.
    static weak var vue: VueAgenda?
    static var enAttente: URL?
    /// Avec l'adresse qui attend : le rendez-vous à ouvrir dans Calendrier une fois sa page affichée (bouton « Agenda »
    /// d'un rappel, touché appli fermée).
    static var agendaEnAttente: URL?
    /// La carte à ouvrir dès que l'appli est au premier plan (bouton « Itinéraire » d'un rappel).
    private static var carteEnAttente: (url: URL, depuis: Date)?

    static func estDuSite(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let hote = url.host?.lowercased(), hotes.contains(hote) else { return false }
        // le chemin décodé (« %2e%2e » est « .. »), et pas un qui remonterait hors du dossier
        let morceaux = url.path.components(separatedBy: "/")
        return morceaux.count > 1 && morceaux[0].isEmpty && morceaux[1] == "appli" && !morceaux.contains("..") && !morceaux.contains(".")
    }

    /// Un chemin de la page (« ?e=... », « ./?e=... ») ou son adresse complète. Avec puisAgenda : une fois la page affichée, ce
    /// rendez-vous s'ouvre dans la fiche d'ajout de Calendrier.
    static func ouvrir(_ adresse: String, puisAgenda agenda: URL? = nil) {
        guard let url = URL(string: adresse, relativeTo: racine)?.absoluteURL, estDuSite(url) else { return }
        if let vue = vue, vue.prete {
            vue.charger(url, puisAgenda: agenda)
        } else {
            enAttente = url
            agendaEnAttente = agenda
        }
    }

    /// onsort://ouvrir?chemin=?onglet=agenda (widgets, essais du simulateur). Un chemin se lit toujours depuis la page.
    static func ouvrirLienAppli(_ url: URL) {
        guard url.scheme?.lowercased() == "onsort",
              let composants = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let chemin = composants.queryItems?.first(where: { $0.name == "chemin" })?.value ?? ""
        ouvrir("./" + chemin.drop(while: { $0 == "/" || $0 == "." }))
    }

    // MARK: les adresses que porte un rappel pour ses boutons

    /// Le rendez-vous au format des agendas, tel que le serveur le nomme : flux.php?id=..., sur le site. Rien d'autre.
    static func rendezVous(_ adresse: String?) -> URL? {
        guard let adresse = adresse, let url = URL(string: adresse, relativeTo: racine)?.absoluteURL,
              estDuSite(url), url.path == "/appli/flux.php", VueAgenda.estUnRendezVous(url) else { return nil }
        return url
    }

    /// L'itinéraire, tel que le serveur le donne : une adresse https de Google Maps ou de Plans. Rien d'autre.
    static func carte(_ adresse: String?) -> URL? {
        guard let adresse = adresse, let url = URL(string: adresse), url.scheme?.lowercased() == "https",
              let hote = url.host?.lowercased() else { return nil }
        let google = hote == "maps.google.com"
            || ((hote == "www.google.com" || hote == "google.com") && url.path.hasPrefix("/maps"))
        return google || hote == "maps.apple.com" ? url : nil
    }

    /// Ouvre la carte : tout de suite si l'appli est au premier plan, sinon dès qu'elle y arrive. Un bouton de
    /// notification fait venir l'appli, et iOS n'ouvre pas une autre appli depuis une appli qui n'est pas encore active.
    static func ouvrirCarte(_ url: URL) {
        if UIApplication.shared.applicationState == .active {
            lancerCarte(url)
        } else {
            carteEnAttente = (url, Date())
        }
    }

    /// L'appli vient de passer au premier plan (SceneDelegate).
    static func appliActive() {
        guard let attente = carteEnAttente else { return }
        carteEnAttente = nil
        // une carte demandée il y a longtemps ne s'ouvre pas par surprise à un retour dans l'appli
        if Date().timeIntervalSince(attente.depuis) < 30 { lancerCarte(attente.url) }
    }

    private static func lancerCarte(_ url: URL) {
        UIApplication.shared.open(url, options: [:]) { ouverte in
            Appli.journal.log("carte : \(ouverte ? "ouverte" : "refusée", privacy: .public)")
        }
    }
}
