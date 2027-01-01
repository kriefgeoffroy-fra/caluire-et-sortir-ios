import SwiftUI
import WidgetKit

/// Le widget d'« On sort » sur l'écran d'accueil : les rendez-vous du jour des villes choisies dans l'appli, puis les rappels
/// de la personne. Il redemande ses données à chaque frise (une par heure au plus, au gré
/// d'iOS) ou quand l'appli le demande (une cloche touchée, l'appli quittée) ; entre deux, la frise change seule à la fin
/// de chaque rendez-vous, à 17 h (« Ce soir ») et à minuit. Données et règles : DonneesWidget ; dessin : VuesWidget.
struct EntreeWidget: TimelineEntry {
    let date: Date
    let contenu: DonneesWidget.Contenu
}

struct FournisseurWidget: TimelineProvider {
    func placeholder(in context: Context) -> EntreeWidget {
        EntreeWidget(date: Date(), contenu: DonneesWidget.exemple())
    }

    /// La galerie des widgets, et l'instant où l'on en pose un. Tant qu'aucun n'est posé, rien n'a été téléchargé : on va chercher les vrais
    /// rendez-vous, deux secondes et demie au plus, pour ne pas y montrer trois cartes vides.
    func getSnapshot(in context: Context, completion: @escaping (EntreeWidget) -> Void) {
        Task {
            if DonneesWidget.enCache.0 == nil {
                await withTaskGroup(of: Void.self) { groupe in
                    groupe.addTask { await DonneesWidget.telecharger() }
                    groupe.addTask { try? await Task.sleep(nanoseconds: 2_500_000_000) }
                    await groupe.next()
                    groupe.cancelAll()
                }
            }
            let maintenant = Date()
            let rien = DonneesWidget.enCache.0 == nil
            completion(EntreeWidget(date: maintenant, contenu: rien ? DonneesWidget.exemple(a: maintenant) : DonneesWidget.contenuEnCache(a: maintenant)))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntreeWidget>) -> Void) {
        Task {
            await DonneesWidget.telecharger()
            let maintenant = Date()
            let entrees = DonneesWidget.moments(depuis: maintenant).map { EntreeWidget(date: $0, contenu: DonneesWidget.contenuEnCache(a: $0)) }
            completion(Timeline(entries: entrees, policy: .after(maintenant.addingTimeInterval(3600))))
        }
    }
}

struct VueEntreeWidget: View {
    @Environment(\.widgetFamily) private var famille
    let entree: EntreeWidget

    var body: some View {
        VueWidget(contenu: entree.contenu, famille: famille)
            .containerBackground(for: .widget) { CouleursWidget.fond }
    }
}

@main
struct WidgetOnSort: Widget {
    /// Ce que dit la galerie des widgets : des rappels, seulement quand l'appli en envoie.
    private static let phrase: String = DonneesWidget.notifications ? "Les rendez-vous du jour dans vos villes, et vos rappels." : "Les rendez-vous du jour dans vos villes."

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "fr.onsorta.widget", provider: FournisseurWidget()) { entree in
            VueEntreeWidget(entree: entree)
        }
        .configurationDisplayName("On sort")
        .description(Self.phrase)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
