import Foundation

/// Le widget d'« On sort » : ses données et ce qu'il affiche, avec les règles de lib/widget.php, de l'écran Widget de la
/// page et du widget Android :
///   - widget.json, un fichier fixe du site : aujourd'hui et les deux jours suivants, pour toutes les villes, avec leurs
///     noms. Seules celles que l'on a choisies dans la page se montrent (PontNatif, « widget.villes ») ;
///   - api.php?quoi=widget&id=numéro : les rappels, si la page a relié ce numéro à l'abonnement aux notifications.
/// Les deux réponses restent dans le groupe d'applis : le widget s'affiche sans réseau, et l'appli comme le widget
/// lisent le même numéro. Ce fichier sert aussi à l'appli (numéro du widget, aperçus des essais du simulateur).
enum DonneesWidget {
    static let groupe = "group.fr.onsorta.app"
    static let adresse = URL(string: "https://onsorta.fr/appli/")!
    static let paris = TimeZone(identifier: "Europe/Paris")!

    /// Vrai quand l'appli a sa clé chez Apple (NotificationsApple, dans les deux Info.plist). Sans notifications, pas de rappels : le
    /// widget n'en parle pas, plutôt que de demander d'activer ce qui n'existe pas encore.
    static let notifications = Bundle.main.object(forInfoDictionaryKey: "NotificationsApple") as? Bool ?? false

    /// Les préférences du groupe d'applis (appli et widget) ; les siennes si le groupe manque.
    static var partage: UserDefaults { UserDefaults(suiteName: groupe) ?? .standard }

    /// Le numéro du widget, tiré au hasard une fois : la page l'envoie au serveur avec l'abonnement aux notifications.
    static func numero() -> String {
        let p = partage
        if let n = p.string(forKey: "numero"), n.range(of: "^[0-9a-f]{32}$", options: .regularExpression) != nil { return n }
        let n = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        p.set(n, forKey: "numero")
        return n
    }

    // MARK: les villes

    /// Celles que le widget montre, dans l'ordre choisi ; aucune tant que l'appli ne les lui a pas dites.
    static var villes: [String] { partage.stringArray(forKey: "villes") ?? [] }

    /// Retient les villes de la page. Ce qui n'a pas la forme d'une ville s'en va, comme ce qui se répète. Vrai si elles changent.
    @discardableResult
    static func regler(villes liste: [String]) -> Bool {
        var gardees: [String] = []
        for v in liste.prefix(40) where !gardees.contains(v) && v.range(of: "^[a-z][a-z-]{1,40}$", options: .regularExpression) != nil { gardees.append(v) }
        guard gardees != villes else { return false }
        partage.set(gardees, forKey: "villes")
        return true
    }

    /// « Écully, Rillieux et Sathonay-Camp ».
    static func dire(_ noms: [String]) -> String {
        noms.count < 2 ? noms.joined() : noms.dropLast().joined(separator: ", ") + " et " + (noms.last ?? "")
    }

    // MARK: ce que le site envoie

    struct Evenement: Codable, Hashable {
        let id: String
        let titre: String
        let debut: String
        let fin: String?
        let lieu: String?
        let theme: String?
        let journee: Bool?
        let annule: Bool?
        let retire: Bool?
        /// celles dont l'appli le montre comme à elles : le match d'un club que deux villes partagent en a deux
        let villes: [String]?
    }

    struct Ville: Codable {
        let cle: String
        let nom: String
    }

    struct Jour: Codable {
        let horaires: [Evenement]
        let journee: [Evenement]
    }

    struct Public: Codable {
        let villes: [Ville]?
        let jours: [String: Jour]

        /// Ce qui se passe ce jour-là dans ces villes-là.
        func chez(_ choisies: [String], _ j: String) -> Jour {
            let garde: (Evenement) -> Bool = { ($0.villes ?? []).contains(where: choisies.contains) }
            return Jour(horaires: (jours[j]?.horaires ?? []).filter(garde), journee: (jours[j]?.journee ?? []).filter(garde))
        }
    }

    struct Rappels: Codable {
        let ok: Bool?
        let lie: Bool?
        let rappels: [Evenement]
    }

    static var enCache: (Public?, Rappels?) {
        let p = partage
        let pub = p.data(forKey: "public").flatMap { try? JSONDecoder().decode(Public.self, from: $0) }
        let rap = p.data(forKey: "rappels").flatMap { try? JSONDecoder().decode(Rappels.self, from: $0) }
        return (pub, rap)
    }

    // MARK: téléchargement

    #if DEBUG
    /// Images de l'App Store (outils/captures.py) : les rendez-vous d'un jour choisi, à la place de ceux du site, jusqu'à la réinstallation de
    /// l'appli. Absent des versions envoyées à Apple.
    static func figer(_ donnees: Data) {
        partage.set(donnees, forKey: "public")
        partage.set(false, forKey: "echec")
        partage.set(true, forKey: "essai-fige")
    }
    #endif

    /// Redemande widget.json (« pas de changement » le plus souvent) et les rappels. Vrai si quelque chose a changé.
    @discardableResult
    static func telecharger() async -> Bool {
        let p = partage
        #if DEBUG
        if p.bool(forKey: "essai-fige") { return false }
        #endif
        var change = false
        var demande = URLRequest(url: adresse.appendingPathComponent("widget.json"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        if let etag = p.string(forKey: "etag"), p.data(forKey: "public") != nil { demande.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        do {
            let (donnees, reponse) = try await URLSession.shared.data(for: demande)
            guard let h = reponse as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if h.statusCode == 200, (h.value(forHTTPHeaderField: "Content-Type") ?? "").contains("json"),
               (try? JSONDecoder().decode(Public.self, from: donnees)) != nil {
                change = change || p.data(forKey: "public") != donnees
                p.set(donnees, forKey: "public")
                p.set(h.value(forHTTPHeaderField: "ETag"), forKey: "etag")
            } else if h.statusCode != 304 {
                // une page de vérification du pare-feu, ou une erreur du serveur : on garde ce qu'on a
                throw URLError(.badServerResponse)
            }
            p.set(false, forKey: "echec")
        } catch {
            p.set(true, forKey: "echec")
        }
        var composants = URLComponents(url: adresse.appendingPathComponent("api.php"), resolvingAgainstBaseURL: false)
        composants?.queryItems = [URLQueryItem(name: "quoi", value: "widget"), URLQueryItem(name: "id", value: numero())]
        if let url = composants?.url,
           let lu = try? await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)),
           (lu.1 as? HTTPURLResponse)?.statusCode == 200,
           let r = try? JSONDecoder().decode(Rappels.self, from: lu.0), r.ok == true {
            change = change || p.data(forKey: "rappels") != lu.0
            p.set(lu.0, forKey: "rappels")
        }
        return change
    }

    // MARK: ce que le widget affiche

    struct Ligne: Identifiable, Hashable {
        enum Genre { case evenement, message }
        let id: String
        var genre: Genre = .evenement
        var titre: String
        var haut: String?
        var quand: String?
        var bas: String?
        var sous: String?
        var theme: String?
        var barre = false
        var cloche = false
        var alerte = false
        var lien: URL?
    }

    struct Contenu: Hashable {
        var titre: String
        var date: String
        var jour: String
        var aujourdhui: [Ligne]
        var rappels: [Ligne]
        /// le lien du titre : la journée dans l'agenda
        var lien: URL
    }

    private static func formateur(_ motif: String, posix: Bool) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: posix ? "en_US_POSIX" : "fr_FR")
        f.timeZone = paris
        f.dateFormat = motif
        return f
    }

    private static let fJour = formateur("yyyy-MM-dd", posix: true)
    private static let fInstant = formateur("yyyy-MM-dd'T'HH:mm", posix: true)
    private static let fLongue = formateur("EEE d MMM", posix: false)
    private static let fCourte = formateur("EEE d", posix: false)
    private static let fFin = formateur("d MMM", posix: false)

    static func jour(_ d: Date) -> String { fJour.string(from: d) }
    static func instant(_ d: Date) -> String { fInstant.string(from: d) }
    static func date(_ s: String) -> Date? { s.count >= 16 ? fInstant.date(from: String(s.prefix(16))) : fJour.date(from: String(s.prefix(10))) }

    private static func maj1(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private static func midi(_ j: String) -> Date { fJour.date(from: j).map { $0.addingTimeInterval(12 * 3600) } ?? Date() }

    /// « 20h30 », « 17h »
    static func heure(_ debut: String) -> String {
        guard debut.count >= 16, let h = Int(debut.dropFirst(11).prefix(2)), let m = Int(debut.dropFirst(14).prefix(2)) else { return "" }
        return "\(h)h" + (m == 0 ? "" : String(format: "%02d", m))
    }
    /// Une date en clair. Le premier du mois s'écrit « 1er », comme dans la page ; iOS écrit « 1 janv. ».
    private static func enClair(_ f: DateFormatter, _ j: String) -> String {
        let s = f.string(from: midi(j))
        return j.hasSuffix("-01") ? s.replacingOccurrences(of: #"\b1\b"#, with: "1er", options: .regularExpression) : s
    }
    /// « Sam. 12 déc. », « Ven. 1er janv. »
    static func dateLongue(_ j: String) -> String { maj1(enClair(fLongue, j)) }
    /// « Ven. 19 », « Ven. 1er »
    static func dateCourte(_ j: String) -> String { maj1(enClair(fCourte, j)) }
    /// « 14 déc. », « 1er janv. »
    static func finCourte(_ j: String) -> String { enClair(fFin, j) }

    static func lienAppli(_ chemin: String) -> URL {
        var c = URLComponents()
        c.scheme = "onsort"
        c.host = "ouvrir"
        c.queryItems = [URLQueryItem(name: "chemin", value: chemin)]
        return c.url ?? adresse
    }

    /// Sous le titre : la ville quand il y en a plusieurs, puis le lieu. « Écully, Médiathèque ».
    private static func ou(_ e: Evenement, _ choisies: [String], _ noms: [String: String]) -> String {
        let lieu = e.lieu ?? ""
        guard choisies.count > 1 else { return lieu }
        let ville = dire((e.villes ?? []).filter(choisies.contains).compactMap { noms[$0] })
        return ville.isEmpty || lieu.isEmpty ? ville + lieu : ville + ", " + lieu
    }

    private static func ligne(_ e: Evenement, rappels: Set<String>, ou: String) -> Ligne {
        let barre = e.annule == true || e.retire == true
        return Ligne(id: e.id, titre: e.titre,
                     sous: e.annule == true ? "Annulé" : e.retire == true ? "Retiré par la Ville" : ou,
                     theme: e.theme, barre: barre, cloche: !barre && rappels.contains(e.id), alerte: barre,
                     lien: lienAppli("?e=" + e.id))
    }

    private static func message(_ texte: String, _ chemin: String) -> Ligne {
        Ligne(id: "message-" + texte, genre: .message, titre: texte, lien: lienAppli(chemin))
    }

    /// Ce que montre le widget à ce moment-là : à heure fixe, ce qui n'est pas fini aujourd'hui (sinon demain), puis la
    /// journée entière ; puis les autres rappels pas encore finis. Rien d'autre que les données gardées : une entrée de la frise du
    /// widget se calcule d'avance, pour 17 h (« Ce soir ») ou pour minuit.
    static func contenu(a maintenant: Date, public pub: Public?, rappels rap: Rappels?, echec: Bool, villes choisies: [String] = DonneesWidget.villes,
                        avecRappels: Bool = DonneesWidget.notifications) -> Contenu {
        let noms = Dictionary((pub?.villes ?? []).map { ($0.cle, $0.nom) }, uniquingKeysWith: { a, _ in a })
        // une ville qui n'est plus dans widget.json ne compte plus : sans elle, rien ne resterait à dire que « Rien de prévu »
        let choisies = noms.isEmpty ? choisies : choisies.filter { noms[$0] != nil }
        let ou: (Evenement) -> String = { DonneesWidget.ou($0, choisies, noms) }
        let auj = jour(maintenant), demain = jour(maintenant.addingTimeInterval(86400)), t = instant(maintenant)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = paris
        var titre = cal.component(.hour, from: maintenant) >= 17 ? "Ce soir" : "Aujourd’hui"
        var j = auj
        let pasFini: (Evenement) -> Bool = { ($0.fin ?? "9") > t }
        var horaires = (pub?.chez(choisies, auj).horaires ?? []).filter(pasFini)
        if horaires.isEmpty, let l = pub?.chez(choisies, demain).horaires, !l.isEmpty {
            j = demain
            titre = "Demain"
            horaires = l.filter(pasFini)
        }
        let longs = (pub?.chez(choisies, j).journee ?? []).filter(pasFini)
        let ids = Set((rap?.rappels ?? []).map(\.id))

        var lignes: [Ligne] = []
        if choisies.isEmpty {
            lignes.append(message("Choisissez vos villes dans l’appli : leurs rendez-vous viendront ici.", ""))
        } else if pub == nil {
            lignes.append(message(echec ? "Pas de connexion pour l’instant. Le widget réessaie tout seul." : "Chargement du programme...", ""))
        } else if horaires.isEmpty && longs.isEmpty {
            lignes.append(message("Rien de prévu aujourd’hui.", "?onglet=agenda"))
        }
        for e in horaires {
            var l = ligne(e, rappels: ids, ou: ou(e))
            l.quand = heure(e.debut)
            lignes.append(l)
        }
        for e in longs {
            var l = ligne(e, rappels: ids, ou: ou(e))
            if let fin = e.fin, fin.count >= 10, String(fin.prefix(10)) > j {
                l.haut = "jusqu’au"
                l.quand = finCourte(String(fin.prefix(10)))
            } else {
                l.quand = "Journée"
            }
            lignes.append(l)
        }

        // « Vos rappels » : ce qui n'est pas fini et pas déjà dans la liste du jour (une séance de cinéma, par exemple)
        let montres = Set((horaires + longs).map(\.id))
        var rappels: [Ligne] = []
        if !avecRappels {
            // rien : la place va aux rendez-vous du jour
        } else if rap?.lie != true {
            rappels.append(message("Activez les notifications dans l’appli pour voir vos rappels ici.", "?onglet=rappels"))
        } else {
            for e in rap?.rappels ?? [] where pasFini(e) && !montres.contains(e.id) {
                var l = ligne(e, rappels: [], ou: ou(e))
                // un rappel commencé avant aujourd'hui (plusieurs jours) porte la date du jour
                let debut = String(e.debut.prefix(10))
                l.quand = dateCourte(debut < auj ? auj : debut)
                if e.debut.count >= 16 { l.bas = heure(e.debut) }
                rappels.append(l)
            }
            if rappels.isEmpty { rappels.append(message("Touchez la cloche d’un rendez-vous pour le retrouver ici.", "?onglet=agenda")) }
        }
        return Contenu(titre: titre, date: dateLongue(j), jour: j, aujourdhui: lignes, rappels: rappels, lien: lienAppli("?jour=" + j))
    }

    static func contenuEnCache(a maintenant: Date) -> Contenu {
        let (pub, rap) = enCache
        return contenu(a: maintenant, public: pub, rappels: rap, echec: partage.bool(forKey: "echec"))
    }

    /// Les moments où le widget change sans réseau : la fin de chaque rendez-vous du jour, 17 h, minuit.
    static func moments(depuis maintenant: Date) -> [Date] {
        let (pub, _) = enCache
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = paris
        let minuit = cal.startOfDay(for: maintenant.addingTimeInterval(86400))
        // toujours là : maintenant, 17 h et minuit ; puis les fins les plus proches, trente moments en tout au plus. Une journée chargée dans
        // douze villes en a davantage, et sans minuit le widget garderait la date de la veille
        var dates: Set<Date> = [maintenant, minuit.addingTimeInterval(60)], fins: Set<Date> = []
        if let dixSept = cal.date(bySettingHour: 17, minute: 0, second: 0, of: maintenant), dixSept > maintenant { dates.insert(dixSept) }
        for k in [jour(maintenant), jour(maintenant.addingTimeInterval(86400))] {
            let siens = pub?.chez(villes, k)
            for e in (siens?.horaires ?? []) + (siens?.journee ?? []) {
                if let f = e.fin.flatMap(date), f > maintenant, f < minuit.addingTimeInterval(86400) { fins.insert(f) }
            }
        }
        return dates.union(fins.sorted().prefix(30 - dates.count)).sorted()
    }

    /// Le contenu de l'aperçu dans la galerie des widgets, quand rien n'est encore téléchargé.
    static func exemple(a maintenant: Date = Date()) -> Contenu {
        let j = jour(maintenant)
        return Contenu(titre: "Aujourd’hui", date: dateLongue(j), jour: j,
                       aujourdhui: [message("Les rendez-vous du jour dans vos villes.", "")],
                       rappels: notifications ? [message("Vos rappels, quand vous avez touché la cloche d’un rendez-vous.", "?onglet=rappels")] : [],
                       lien: lienAppli(""))
    }
}
