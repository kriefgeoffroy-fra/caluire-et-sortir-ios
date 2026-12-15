import Foundation

/// Les adresses que l'appli ouvre chez elle : celles du site, et rien d'autre.
enum Navigation {
    static let racine = URL(string: "https://caluire-et-sortir.fr/")!
    static let hotes: Set<String> = ["caluire-et-sortir.fr", "www.caluire-et-sortir.fr"]

    /// L'écran de la page, quand il existe ; sinon l'adresse attend qu'il soit prêt.
    static weak var vue: VueAgenda?
    static var enAttente: URL?

    static func estDuSite(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let hote = url.host?.lowercased() else { return false }
        return hotes.contains(hote)
    }

    /// Un chemin du site (« /?e=... ») ou une adresse complète du site.
    static func ouvrir(_ adresse: String) {
        guard let url = URL(string: adresse, relativeTo: racine)?.absoluteURL, estDuSite(url) else { return }
        if let vue = vue, vue.prete {
            vue.charger(url)
        } else {
            enAttente = url
        }
    }

    /// caluireetsortir://ouvrir?chemin=/?onglet=agenda (widgets, essais du simulateur).
    static func ouvrirLienAppli(_ url: URL) {
        guard url.scheme?.lowercased() == "caluireetsortir",
              let composants = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let chemin = composants.queryItems?.first(where: { $0.name == "chemin" })?.value ?? "/"
        ouvrir(chemin.hasPrefix("/") ? chemin : "/" + chemin)
    }
}
