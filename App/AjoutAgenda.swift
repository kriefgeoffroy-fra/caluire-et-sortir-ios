import UIKit
import EventKit
import EventKitUI

/// « Agenda » sur une fiche : le rendez-vous s'ouvre dans la fiche d'ajout de Calendrier, déjà remplie.
/// Depuis iOS 17, cette fiche s'affiche sans demander l'accès à l'agenda : l'appli ne lit rien de l'agenda.
final class AjoutAgenda: NSObject, EKEventEditViewDelegate {
    static let partage = AjoutAgenda()
    private let magasin = EKEventStore()

    /// Faux si le fichier ne contient aucun rendez-vous lisible.
    func presenter(ics: String, depuis vue: UIViewController) -> Bool {
        guard let rdv = Ics.premierRendezVous(ics) else { return false }
        let evenement = EKEvent(eventStore: magasin)
        evenement.title = rdv.titre
        evenement.startDate = rdv.debut
        evenement.endDate = rdv.fin
        evenement.isAllDay = rdv.journee
        evenement.location = rdv.lieu
        evenement.notes = rdv.notes
        evenement.url = rdv.url
        let fiche = EKEventEditViewController()
        fiche.eventStore = magasin
        fiche.event = evenement
        fiche.editViewDelegate = self
        return VueAgenda.presenterDessus(fiche, depuis: vue)
    }

    func eventEditViewController(_ controller: EKEventEditViewController,
                                 didCompleteWith action: EKEventEditViewAction) {
        if action == .saved { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        controller.dismiss(animated: true)
    }
}

struct RendezVousIcs {
    var titre: String
    var debut: Date
    var fin: Date
    var journee: Bool
    var lieu: String?
    var notes: String?
    var url: URL?
}

/// Lecture du premier VEVENT d'un fichier iCalendar (RFC 5545), tel que flux.php le fabrique.
enum Ics {
    static let fuseauParDefaut = TimeZone(identifier: "Europe/Paris") ?? .current

    static func premierRendezVous(_ texte: String) -> RendezVousIcs? {
        var champs: [String: (parametres: [String: String], valeur: String)] = [:]
        var dedans = false
        for ligne in lignesDepliees(texte) {
            if ligne.uppercased() == "BEGIN:VEVENT" { dedans = true; continue }
            if ligne.uppercased() == "END:VEVENT" { break }
            guard dedans, let (nom, parametres, valeur) = propriete(ligne) else { continue }
            if champs[nom] == nil { champs[nom] = (parametres, valeur) }
        }
        guard let depart = champs["DTSTART"], let (debut, journee) = date(depart.valeur, depart.parametres) else {
            return nil
        }
        var fin: Date
        if let arrivee = champs["DTEND"], let (jourFin, _) = date(arrivee.valeur, arrivee.parametres) {
            fin = jourFin
            // la fin d'une journée entière est exclusive : le lendemain à minuit
            if journee { fin = fin.addingTimeInterval(-1) }
        } else {
            fin = journee ? debut.addingTimeInterval(86_399) : debut.addingTimeInterval(3_600)
        }
        if fin < debut { fin = debut }
        let titre = champs["SUMMARY"].map { texteEchappe($0.valeur) } ?? "Rendez-vous à Caluire"
        let lieu = champs["LOCATION"].map { texteEchappe($0.valeur) }.flatMap { $0.isEmpty ? nil : $0 }
        let notes = champs["DESCRIPTION"].map { texteEchappe($0.valeur) }.flatMap { $0.isEmpty ? nil : $0 }
        let url = champs["URL"].flatMap { URL(string: $0.valeur.trimmingCharacters(in: .whitespaces)) }
        return RendezVousIcs(titre: titre, debut: debut, fin: fin, journee: journee, lieu: lieu, notes: notes, url: url)
    }

    /// Les lignes longues sont repliées : une ligne qui commence par une espace continue la précédente.
    static func lignesDepliees(_ texte: String) -> [String] {
        var lignes: [String] = []
        let brutes = texte.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for brute in brutes.components(separatedBy: "\n") {
            if (brute.hasPrefix(" ") || brute.hasPrefix("\t")), !lignes.isEmpty {
                lignes[lignes.count - 1] += String(brute.dropFirst())
            } else if !brute.isEmpty {
                lignes.append(brute)
            }
        }
        return lignes
    }

    /// NOM;PARAM=valeur;PARAM="valeur:avec deux-points":VALEUR
    static func propriete(_ ligne: String) -> (String, [String: String], String)? {
        var entreGuillemets = false
        var coupure: String.Index?
        for i in ligne.indices {
            let c = ligne[i]
            if c == "\"" { entreGuillemets.toggle() } else if c == ":" && !entreGuillemets { coupure = i; break }
        }
        guard let deuxPoints = coupure else { return nil }
        let tete = ligne[..<deuxPoints]
        let valeur = String(ligne[ligne.index(after: deuxPoints)...])
        var morceaux = tete.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        guard !morceaux.isEmpty else { return nil }
        let nom = morceaux.removeFirst().uppercased()
        var parametres: [String: String] = [:]
        for morceau in morceaux {
            let paire = morceau.split(separator: "=", maxSplits: 1).map(String.init)
            if paire.count == 2 {
                parametres[paire[0].uppercased()] = paire[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return (nom, parametres, valeur)
    }

    /// 20261215 (journée), 20261215T180000 (heure du fuseau TZID, Paris par défaut), 20261215T170000Z (UTC).
    static func date(_ valeur: String, _ parametres: [String: String]) -> (Date, Bool)? {
        let v = valeur.trimmingCharacters(in: .whitespaces)
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        let fuseau = parametres["TZID"].flatMap { TimeZone(identifier: $0) } ?? fuseauParDefaut
        if parametres["VALUE"]?.uppercased() == "DATE" || v.count == 8 {
            format.timeZone = fuseau
            format.dateFormat = "yyyyMMdd"
            return format.date(from: String(v.prefix(8))).map { ($0, true) }
        }
        if v.hasSuffix("Z") || v.hasSuffix("z") {
            format.timeZone = TimeZone(identifier: "UTC")
            format.dateFormat = "yyyyMMdd'T'HHmmss"
            return format.date(from: String(v.dropLast())).map { ($0, false) }
        }
        format.timeZone = fuseau
        format.dateFormat = "yyyyMMdd'T'HHmmss"
        return format.date(from: v).map { ($0, false) }
    }

    /// \n, \, \; et \\ dans les textes.
    static func texteEchappe(_ valeur: String) -> String {
        var resultat = ""
        var echappe = false
        for c in valeur {
            if echappe {
                resultat.append(c == "n" || c == "N" ? "\n" : c)
                echappe = false
            } else if c == "\\" {
                echappe = true
            } else {
                resultat.append(c)
            }
        }
        return resultat.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
