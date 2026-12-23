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
        let avec = DonneesWidget.contenu(a: maintenant, public: pub, rappels: rappels, echec: DonneesWidget.partage.bool(forKey: "echec"))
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
        let expo = DonneesWidget.Evenement(id: "a", titre: "Exposition de l’atrium", debut: "2026-12-20", fin: "2027-02-01",
                                           lieu: "Hôtel de Ville", theme: "culture", journee: true, annule: nil, retire: nil)
        let concert = DonneesWidget.Evenement(id: "b", titre: "Concert du Nouvel An", debut: "2027-01-01T18:00", fin: "2027-01-01T19:30",
                                              lieu: "Radiant-Bellevue", theme: "culture", journee: false, annule: nil, retire: nil)
        let match = DonneesWidget.Evenement(id: "c", titre: "Handball, seniors", debut: "2027-02-01T20:30", fin: "2027-02-01T22:30",
                                            lieu: "Gymnase Senard", theme: "sport", journee: false, annule: nil, retire: nil)
        let premier = DonneesWidget.contenu(a: DonneesWidget.date("2027-01-01T10:00") ?? maintenant,
                                            public: DonneesWidget.Public(jours: ["2027-01-01": DonneesWidget.Jour(horaires: [concert], journee: [expo])]),
                                            rappels: DonneesWidget.Rappels(ok: true, lie: true, rappels: [match]), echec: false)
        for (famille, taille, nom) in tailles {
            let rendu = ImageRenderer(content: VueWidget(contenu: premier, famille: famille).padding(16)
                .frame(width: taille.width, height: taille.height).background(CouleursWidget.fond).environment(\.colorScheme, .light))
            rendu.scale = 3
            if let png = rendu.uiImage?.pngData() { try? png.write(to: dossier.appendingPathComponent("widget-premier-\(nom).png")) }
        }
        Appli.journal.log("widget : aperçus écrits (\(n)), données \(pub == nil ? "absentes" : "lues", privacy: .public), rappels \(lus?.lie == true ? "du serveur" : "d’essai", privacy: .public)")
    }
}
#endif
