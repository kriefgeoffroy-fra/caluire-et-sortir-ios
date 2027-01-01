import SwiftUI
import UIKit
import WidgetKit

/// Les couleurs de la page : sol, textes, bleu nuit et jaune de l'icône, en clair et en sombre. La cloche est bleue en clair :
/// le jaune ne s'y lirait pas.
enum CouleursWidget {
    private static func rgb(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    private static func paire(_ clair: UInt32, _ sombre: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? rgb(sombre) : rgb(clair) })
    }
    static let fond = paire(0xFFFFFF, 0x131722)
    static let texte = paire(0x0B0D14, 0xEEF0F7)
    static let texte2 = paire(0x525A70, 0xA3AAC0)
    static let teinte = paire(0x22306B, 0xB8C4DA)
    static let lampe = paire(0x22306B, 0xFFD95C)
    static let direct = paire(0xD61F3B, 0xFF4D5E)

    /// La couleur du thème, comme les affiches de la page ; le bleu de l'appli sinon.
    static func theme(_ t: String?) -> Color {
        let v: UInt32
        switch t {
        case "sport": v = 0xE5483F
        case "culture": v = 0x7856FF
        case "cinema": v = 0xA4133C
        case "fetes": v = 0xFF6A55
        case "famille": v = 0xFF92C2
        case "ateliers": v = 0x3FD49B
        case "municipal": v = 0x18708F
        case "solidarite": v = 0xE0407A
        default: return teinte
        }
        return Color(rgb(v))
    }
}

/// Le widget, dans ses trois tailles : la tête (icône, « Aujourd’hui », la date), les rendez-vous, puis « Vos rappels ».
/// Le même dessin que l'aperçu de l'écran Widget de la page et que le widget Android.
struct VueWidget: View {
    let contenu: DonneesWidget.Contenu
    let famille: WidgetFamily

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if famille == .systemSmall {
                petit
            } else {
                Link(destination: contenu.lien) { entete }
                    .padding(.bottom, 6)
                let n = places.jour, r = places.rappels
                ForEach(contenu.aujourdhui.prefix(n)) { l in lien(l) { LigneWidget(ligne: l) } }
                if r > 0 {
                    // le moyen n'a pas la hauteur du titre « Vos rappels », qui poussait le sien hors du cadre : sa ligne porte la cloche
                    if famille == .systemLarge {
                        Link(destination: DonneesWidget.lienAppli("?onglet=rappels")) { section }
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                    }
                    ForEach(contenu.rappels.prefix(r)) { l in lien(l) { LigneWidget(ligne: l, cloche: famille != .systemLarge) } }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(famille == .systemSmall ? contenu.lien : nil)
    }

    /// Lignes du jour et rappels montrés : le moyen garde toujours une ligne pour les rappels, le grand trois au plus. Sans
    /// rappels à montrer (pas de notifications), leur place va au jour.
    private var places: (jour: Int, rappels: Int) {
        let r = min(contenu.rappels.count, famille == .systemLarge ? 3 : 1)
        let n = min(contenu.aujourdhui.count, famille == .systemLarge ? 7 - r : r > 0 ? 2 : 3)
        return (n, r)
    }

    private var icone: some View {
        Image("IconeWidget")
            .resizable()
            .frame(width: 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .accessibilityHidden(true)
    }

    private var titre: some View {
        Text(contenu.titre)
            .font(.system(size: 17, weight: .black).width(.expanded))
            .foregroundStyle(CouleursWidget.texte)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private var entete: some View {
        HStack(spacing: 6) {
            icone
            titre
            Spacer(minLength: 4)
            Text(contenu.date)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CouleursWidget.texte2)
                .lineLimit(1)
        }
    }

    private var section: some View {
        HStack(spacing: 4) {
            Image(systemName: "bell")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(CouleursWidget.lampe)
            Text("Vos rappels".uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(CouleursWidget.texte2)
        }
    }

    /// Le petit : la tête sur deux lignes, puis deux rendez-vous sans leur lieu.
    private var petit: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) { icone; titre }
            Text(contenu.date)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CouleursWidget.texte2)
                .padding(.top, 2)
                .padding(.bottom, 8)
            ForEach(contenu.aujourdhui.prefix(2)) { l in LigneWidget(ligne: l, compacte: true) }
        }
    }

    @ViewBuilder
    private func lien<C: View>(_ l: DonneesWidget.Ligne, @ViewBuilder _ vue: () -> C) -> some View {
        if let url = l.lien { Link(destination: url) { vue() } } else { vue() }
    }
}

/// Un rendez-vous : la barre de son thème, l'heure (ou le jour), le titre et le lieu ; la cloche s'il a un rappel.
struct LigneWidget: View {
    let ligne: DonneesWidget.Ligne
    /// Le petit widget : sans le lieu, et le titre peut prendre deux lignes, dans une colonne où une seule n'en disait qu'un mot.
    var compacte = false
    /// Un rappel que rien d'autre n'annonce : la cloche, même si la ligne ne la porte pas.
    var cloche = false

    var body: some View {
        if ligne.genre == .message {
            // aligné à gauche : un lien (Link) centre sinon les phrases sur deux lignes
            Text(ligne.titre)
                .font(.system(size: 13))
                .foregroundStyle(CouleursWidget.texte2)
                .multilineTextAlignment(.leading)
                .lineLimit(compacte ? 3 : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3)
        } else {
            HStack(alignment: .center, spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(CouleursWidget.theme(ligne.theme))
                    .frame(width: 4, height: compacte ? 26 : 30)
                VStack(alignment: .leading, spacing: 0) {
                    if let haut = ligne.haut {
                        Text(haut).font(.system(size: 10)).foregroundStyle(CouleursWidget.texte2)
                    }
                    // « 1er févr. », le plus long, tient aussi dans la colonne du petit widget
                    Text(ligne.quand ?? "")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(CouleursWidget.teinte)
                        .lineLimit(1)
                        .minimumScaleFactor(compacte ? 0.75 : 0.85)
                    if let bas = ligne.bas {
                        Text(bas).font(.system(size: 10.5)).foregroundStyle(CouleursWidget.texte2)
                    }
                }
                .frame(width: compacte ? 44 : 56, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(ligne.titre)
                            .strikethrough(ligne.barre)
                            .font(.system(size: compacte ? 13 : 14, weight: .semibold))
                            .foregroundStyle(CouleursWidget.texte)
                            .multilineTextAlignment(.leading)
                            .lineLimit(compacte ? 2 : 1)
                        if ligne.cloche || cloche {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(CouleursWidget.lampe)
                                .accessibilityLabel("Rappel posé")
                        }
                    }
                    if !compacte, let sous = ligne.sous, !sous.isEmpty {
                        Text(sous)
                            .font(.system(size: 11.5, weight: ligne.alerte ? .semibold : .regular))
                            .foregroundStyle(ligne.alerte ? CouleursWidget.direct : CouleursWidget.texte2)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, compacte ? 2 : 3)
        }
    }
}
