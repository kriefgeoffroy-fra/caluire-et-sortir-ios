#if DEBUG
import SwiftUI
import UIKit
import WidgetKit

/// Essai du simulateur (-essai widget) : iOS ne laisse pas poser un widget sur l'écran d'accueil depuis la ligne de
/// commande, alors l'appli dessine le widget elle-même (VueWidget, le même dessin), dans ses trois tailles, en clair et
/// en sombre, avec les données en ligne (widget.json). L'API du site ne répond pas aux machines de GitHub : les rappels
/// de l'aperçu sont pris parmi les rendez-vous des jours suivants. Fichiers : Documents/widget-<taille>-<mode>.png,
/// relevés par outils/simulateur.sh. Absent des versions envoyées à Apple.
enum ApercuWidget {
    @MainActor
    static func ecrire() async {
        await DonneesWidget.telecharger()
        let (pub, lus) = DonneesWidget.enCache
        var rappels = lus
        if rappels?.lie != true, let pub {
            let suivants = pub.jours.keys.sorted().dropFirst().flatMap { pub.jours[$0]?.horaires ?? [] }
            rappels = DonneesWidget.Rappels(ok: true, lie: true, rappels: Array(suivants.prefix(3)))
        }
        let maintenant = Date()
        // sans villes choisies dans la page : trois, le temps de l'aperçu
        if DonneesWidget.villes.isEmpty { DonneesWidget.regler(villes: ["ecully", "rillieux-la-pape", "sathonay-camp"]) }
        // avec ses rappels, comme quand l'appli aura sa clé chez Apple ; et tel qu'il est aujourd'hui
        let avec = DonneesWidget.contenu(a: maintenant, public: pub, rappels: rappels, echec: DonneesWidget.partage.bool(forKey: "echec"), avecRappels: true)
        let sans = DonneesWidget.contenu(a: maintenant, public: pub, rappels: nil, echec: false)
        let tailles: [(WidgetFamily, CGSize, String)] = [
            (.systemSmall, CGSize(width: 170, height: 170), "petit"),
            (.systemMedium, CGSize(width: 364, height: 170), "moyen"),
            (.systemLarge, CGSize(width: 364, height: 382), "grand"),
        ]
        let dossier = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var n = 0
        for (famille, taille, nom) in tailles {
            for (schema, mode) in [(ColorScheme.light, "clair"), (ColorScheme.dark, "sombre")] {
                // le moyen sombre montre la phrase des rappels d'une appli sans notifications
                let vue = VueWidget(contenu: nom == "moyen" && schema == .dark ? sans : avec, famille: famille)
                    .padding(16)
                    .frame(width: taille.width, height: taille.height)
                    .background(CouleursWidget.fond)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .environment(\.colorScheme, schema)
                let rendu = ImageRenderer(content: vue)
                rendu.scale = 3
                if let png = rendu.uiImage?.pngData(), (try? png.write(to: dossier.appendingPathComponent("widget-\(nom)-\(mode).png"))) != nil {
                    n += 1
                }
            }
        }
        let montres = avec.aujourdhui.filter { $0.genre == .evenement }.count
        Appli.journal.log("widget : aperçus écrits (\(n)), \(montres) rendez-vous, données \(pub == nil ? "absentes" : "lues", privacy: .public), rappels \(lus?.lie == true ? "du serveur" : "d’essai", privacy: .public)")
    }
}
#endif
