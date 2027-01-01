import UIKit
import WebKit
import WidgetKit
import os

/// Le pont entre la page et l'iPhone : un seul canal, « natif », que pont.js appelle et qui répond par une promesse.
/// Il n'écoute que la page principale du site.
final class PontNatif: NSObject, WKScriptMessageHandlerWithReply {
    private weak var vue: VueAgenda?

    init(vue: VueAgenda) {
        self.vue = vue
        super.init()
    }

    /// pont.js, avec l'état des notifications et la taille du texte au moment où la page s'ouvre.
    static func script(permission: String) -> String {
        guard let url = Bundle.main.url(forResource: "pont", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            Appli.journal.error("pont.js absent de l'appli")
            return ""
        }
        return source
            .replacingOccurrences(of: "__PERMISSION__", with: permission)
            .replacingOccurrences(of: "__VERSION__", with: Appli.version)
            .replacingOccurrences(of: "__WIDGET__", with: DonneesWidget.numero())
            .replacingOccurrences(of: "__TEXTE__", with: String(Appli.tailleTexte))
            .replacingOccurrences(of: "__NOTIFICATIONS__", with: Appli.notifications ? "oui" : "non")
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame,
              let url = message.frameInfo.request.url, Navigation.estDuSite(url) else {
            replyHandler(nil, "Refusé")
            return
        }
        guard let corps = message.body as? [String: Any], let action = corps["action"] as? String else {
            replyHandler(nil, "Message illisible")
            return
        }
        switch action {
        case "notifications.autoriser":
            Notifications.partage.autoriser(depuis: vue) { etat in replyHandler(["permission": etat], nil) }
        case "notifications.jeton":
            let demander = corps["demander"] as? Bool ?? false
            Notifications.partage.jeton(demander: demander) { reponse in replyHandler(reponse, nil) }
        case "notifications.renouvele":
            Notifications.partage.renouvellementFait()
            replyHandler(["ok": true], nil)
        case "notifications.oublier":
            Notifications.partage.oublier()
            replyHandler(["ok": true], nil)
        case "partager":
            guard let vue = vue else {
                replyHandler(["partage": false], nil)
                return
            }
            vue.partager(texte: corps["texte"] as? String ?? "",
                         adresse: corps["url"] as? String ?? "",
                         titre: corps["titre"] as? String ?? "") { fait in replyHandler(["partage": fait], nil) }
        case "vibrer":
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            replyHandler(["ok": true], nil)
        case "widget.recharger":
            // une cloche touchée ou retirée : le widget redemande ses rappels
            WidgetCenter.shared.reloadAllTimelines()
            replyHandler(["ok": true], nil)
        case "widget.villes":
            // les villes choisies dans la page, à l'ouverture puis à chaque changement : le widget ne montre qu'elles
            if DonneesWidget.regler(villes: corps["villes"] as? [String] ?? []) { WidgetCenter.shared.reloadAllTimelines() }
            replyHandler(["ok": true], nil)
        default:
            replyHandler(nil, "Action inconnue")
        }
    }
}
