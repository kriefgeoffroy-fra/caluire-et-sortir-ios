import UIKit
import WebKit
import SafariServices
import os

enum Appli {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
    /// Vrai quand l'appli a sa clé chez Apple et que le serveur sait s'en servir (NotificationsApple, dans Info.plist).
    static let notifications = Bundle.main.object(forInfoDictionaryKey: "NotificationsApple") as? Bool ?? false
    /// Journal lu par les essais du simulateur (sous-système de l'appli).
    static let journal = Logger(subsystem: "fr.onsorta.app", category: "appli")
    /// La taille du texte réglée sur l'iPhone (Réglages, « Taille du texte »), en pourcentage de la taille ordinaire :
    /// 100 au réglage d'origine. Safari ne la donne pas aux pages ; l'appli la passe à la sienne (pont.js). De 100 à
    /// 200 : la page est écrite pour suivre jusqu'au double, où s'arrêtent les plus grandes tailles d'accessibilité ;
    /// un réglage plus petit que l'ordinaire ne rapetisse rien (sous 16 px, l'iPhone zoomerait sur les champs de saisie).
    static var tailleTexte: Int {
        let echelle = UIFontMetrics(forTextStyle: .body).scaledValue(for: 100)
        return Int(min(max(echelle, 100), 200).rounded())
    }
}

/// L'écran unique : la page de onsorta.fr/appli en plein écran.
/// La page se met à jour comme le site ; l'appli ajoute autour ce que le navigateur ne fait pas sur iPhone.
final class VueAgenda: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private var web: WKWebView?
    /// Le même écran que le lancement d'iOS, tant que la page n'est pas affichée.
    private let voile = UIView()
    private let roue = UIActivityIndicatorView(style: .medium)
    /// Pas de réseau à la première ouverture.
    private let panne = UIView()
    private var pageAffichee = false
    /// Les rendez-vous téléchargés pour Calendrier, et le fichier où chacun arrive.
    private var telechargements: [ObjectIdentifier: URL] = [:]
    /// L'état des notifications donné à la page à son chargement (pont.js).
    private var permission = "default"
    /// « Agenda » touché sur un rappel : le rendez-vous à ouvrir dans Calendrier quand sa page sera affichée. La
    /// navigation est celle de cette page-là : une autre page ouverte entre-temps n'ouvre rien.
    private var agendaApres: (navigation: WKNavigation, adresse: URL)?

    var prete: Bool { web != nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "FondPage")
        preparerVoile()
        preparerPanne()
        Navigation.vue = self
        #if DEBUG
        // images de l'App Store : le widget montre les rendez-vous du jour choisi (outils/captures.py)
        if let donnees = Self.consigne("ESSAI_WIDGET")?.data(using: .utf8) { DonneesWidget.figer(donnees) }
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(tailleTexteChangee),
                                               name: UIContentSizeCategory.didChangeNotification, object: nil)
        Notifications.partage.permission { [weak self] etat in self?.demarrer(permission: etat) }
    }

    // MARK: la page

    private func demarrer(permission: String) {
        self.permission = permission
        let configuration = WKWebViewConfiguration()
        // le site est déclaré dans Info.plist (WKAppBoundDomains) : c'est ce qui ouvre le service worker à la page
        configuration.limitsNavigationsToAppBoundDomains = true
        configuration.applicationNameForUserAgent = "Mobile/15E148 OnSort-iOS/\(Appli.version)"
        configuration.allowsInlineMediaPlayback = true
        // ce que la page voudrait jouer d'elle-même, comme dans l'appli Android. À poser avant de créer la vue
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.dataDetectorTypes = []
        let contenu = configuration.userContentController
        contenu.addScriptMessageHandler(PontNatif(vue: self), contentWorld: .page, name: "natif")
        poserPont(contenu)

        let web = WKWebView(frame: view.bounds, configuration: configuration)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        // la page gère elle-même l'encoche et la barre du bas (viewport-fit=cover, env(safe-area-inset-*))
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        #if DEBUG
        web.isInspectable = true
        #endif
        web.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(web, at: 0)
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        var depart = Navigation.enAttente ?? Navigation.racine
        let agenda = Navigation.agendaEnAttente
        Navigation.enAttente = nil
        Navigation.agendaEnAttente = nil
        #if DEBUG
        // essais du simulateur : lancée avec -adresse ?onglet=agenda, l'appli s'ouvre sur cette adresse de la page
        if let essai = UserDefaults.standard.string(forKey: "adresse"),
           let url = URL(string: essai, relativeTo: Navigation.racine)?.absoluteURL, Navigation.estDuSite(url) {
            depart = url
        }
        #endif
        self.web = web
        suivreAgenda(web.load(URLRequest(url: depart)), agenda)
    }

    /// Une adresse du site (notification touchée, lien, widget) : la page la sait lire (?e=, ?onglet=). Avec puisAgenda
    /// (bouton « Agenda » d'un rappel) : une fois cette page affichée, le rendez-vous s'ouvre dans Calendrier.
    func charger(_ url: URL, puisAgenda agenda: URL? = nil) {
        guard let web = web else {
            Navigation.enAttente = url
            Navigation.agendaEnAttente = agenda
            return
        }
        // un autre site resté ouvert par-dessus l'appli (Safari intégré) cacherait la page demandée
        if presentedViewController is SFSafariViewController { dismiss(animated: false) }
        suivreAgenda(web.load(URLRequest(url: url)), agenda)
    }

    /// Le rendez-vous à ouvrir dans Calendrier après cette navigation ; sans lui, plus rien n'attend.
    private func suivreAgenda(_ navigation: WKNavigation?, _ agenda: URL?) {
        if let navigation = navigation, let agenda = agenda {
            agendaApres = (navigation, agenda)
        } else {
            agendaApres = nil
        }
    }

    /// pont.js porte l'état des notifications et la taille du texte du moment. Il se repose quand l'un des deux change :
    /// la page ouverte est prévenue tout de suite, et la suivante (lien, notification, widget) part des bonnes valeurs.
    private func poserPont(_ contenu: WKUserContentController) {
        contenu.removeAllUserScripts()
        contenu.addUserScript(WKUserScript(source: PontNatif.script(permission: permission),
                                           injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true,
                                           in: .page))
        #if DEBUG
        // essais du simulateur : lancée avec -essai-villes ecully:rillieux-la-pape, l'appli s'ouvre comme si on les avait choisies.
        // (pas « villes » tout court : un argument passe avant tout réglage du même nom, et le widget range les siennes sous celui-là)
        if let villes = UserDefaults.standard.string(forKey: "essai-villes")?.split(separator: ":").map(String.init),
           let liste = try? JSONSerialization.data(withJSONObject: villes), let texte = String(data: liste, encoding: .utf8) {
            contenu.addUserScript(WKUserScript(source: "if (localStorage.getItem('essai-villes') !== \(litteral(texte))) {"
                                                + " for (const c of ['essai-villes', 'sortir-appli-villes']) localStorage.setItem(c, \(litteral(texte))); }"
                                                + " sessionStorage.setItem('sortir-appli-ouverture', '1');",
                                               injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        if let avant = Self.consigne("ESSAI_AVANT") {
            contenu.addUserScript(WKUserScript(source: avant, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        #endif
    }

    func permissionChangee(_ etat: String) {
        guard let web = web else { return }
        if etat != permission {
            permission = etat
            poserPont(web.configuration.userContentController)
        }
        web.evaluateJavaScript("window.__onSortNatif && window.__onSortNatif.permission(\(litteral(etat)))")
    }

    /// La taille du texte a changé dans les Réglages de l'iPhone.
    @objc private func tailleTexteChangee() {
        guard let web = web else { return }
        poserPont(web.configuration.userContentController)
        web.evaluateJavaScript("window.__onSortNatif && window.__onSortNatif.texte && window.__onSortNatif.texte(\(Appli.tailleTexte))")
    }

    // MARK: ce qui se passe quand on touche un lien

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        switch url.scheme?.lowercased() ?? "" {
        case "https", "http":
            if Navigation.estDuSite(url) {
                if url.path == "/appli/flux.php" {
                    if Self.estUnRendezVous(url) {
                        // comme dans le navigateur : le rendez-vous se télécharge, puis s'ouvre dans Calendrier
                        decisionHandler(.download)
                    } else {
                        decisionHandler(.cancel)
                        abonnerAgenda(url)
                    }
                } else {
                    decisionHandler(.allow)
                }
            } else if navigationAction.targetFrame?.isMainFrame ?? true {
                decisionHandler(.cancel)
                ouvrirAilleurs(url)
            } else {
                decisionHandler(.allow)
            }
        case "about", "blob", "data":
            decisionHandler(.allow)
        case "tel", "mailto", "sms", "facetime", "maps", "webcal":
            decisionHandler(.cancel)
            UIApplication.shared.open(url)
        default:
            decisionHandler(.cancel)
        }
    }

    /// Les liens qui ouvrent un nouvel onglet (target="_blank").
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        let schema = url.scheme?.lowercased() ?? ""
        if Navigation.estDuSite(url) {
            webView.load(URLRequest(url: url))
        } else if schema == "https" || schema == "http" {
            ouvrirAilleurs(url)
        } else if schema != "javascript" {
            UIApplication.shared.open(url)
        }
        return nil
    }

    /// Un autre site s'ouvre par-dessus l'appli (Safari intégré) ; une carte ou un itinéraire, dans l'appli de cartes.
    private func ouvrirAilleurs(_ url: URL) {
        let hote = url.host?.lowercased() ?? ""
        if hote == "maps.apple.com" || hote == "maps.google.com"
            || (hote.hasSuffix("google.com") && url.path.hasPrefix("/maps")) {
            UIApplication.shared.open(url)
            return
        }
        let safari = SFSafariViewController(url: url)
        safari.preferredControlTintColor = UIColor(named: "AccentColor")
        safari.dismissButtonStyle = .close
        presenter(safari)
    }

    /// « Agenda » sur une fiche : flux.php?id=... donne le rendez-vous au format des calendriers. Sans id, c'est
    /// l'abonnement à l'agenda.
    static func estUnRendezVous(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "id" }) ?? false
    }

    /// L'abonnement à tout l'agenda part dans Calendrier, qui le met à jour seul.
    private func abonnerAgenda(_ url: URL) {
        var abonnement = URLComponents(url: url, resolvingAgainstBaseURL: false)
        abonnement?.scheme = "webcal"
        if let webcal = abonnement?.url { UIApplication.shared.open(webcal) }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        if let reponse = response as? HTTPURLResponse, reponse.statusCode != 200 {
            Appli.journal.error("agenda : le serveur a répondu \(reponse.statusCode)")
        }
        let fichier = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ics")
        telechargements[ObjectIdentifier(download)] = fichier
        completionHandler(fichier)
    }

    /// Le rendez-vous est arrivé : la fiche d'ajout de Calendrier s'ouvre, déjà remplie.
    func downloadDidFinish(_ download: WKDownload) {
        guard let fichier = telechargements.removeValue(forKey: ObjectIdentifier(download)) else { return }
        defer { try? FileManager.default.removeItem(at: fichier) }
        if let ics = try? String(contentsOf: fichier, encoding: .utf8) {
            if AjoutAgenda.partage.presenter(ics: ics, depuis: self) {
                Appli.journal.log("agenda : fiche d'ajout ouverte")
                return
            }
            Appli.journal.error("agenda : rendez-vous illisible \(String(ics.prefix(300)), privacy: .public)")
        }
        signaler("Ce rendez-vous n’a pas pu être ajouté à l’agenda. Vérifiez la connexion, puis réessayez.")
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let fichier = telechargements.removeValue(forKey: ObjectIdentifier(download)) {
            try? FileManager.default.removeItem(at: fichier)
        }
        Appli.journal.error("agenda : téléchargement impossible \(String(describing: error), privacy: .public)")
        signaler("Ce rendez-vous n’a pas pu être ajouté à l’agenda. Vérifiez la connexion, puis réessayez.")
    }

    /// Le partage de l'iPhone, pour « Inviter un ami » quand la page n'a pas navigator.share.
    func partager(texte: String, adresse: String, titre: String, fini: @escaping (Bool) -> Void) {
        var elements: [Any] = []
        if !texte.isEmpty { elements.append(texte) }
        if !adresse.isEmpty, let url = URL(string: adresse) { elements.append(url) }
        if elements.isEmpty, !titre.isEmpty { elements.append(titre) }
        guard !elements.isEmpty else {
            fini(false)
            return
        }
        var repondu = false
        let feuille = UIActivityViewController(activityItems: elements, applicationActivities: nil)
        feuille.completionWithItemsHandler = { _, fait, _, _ in
            guard !repondu else { return }
            repondu = true
            fini(fait)
        }
        feuille.popoverPresentationController?.sourceView = view
        presenter(feuille, sinon: {
            repondu = true
            fini(false)
        })
    }

    // MARK: alertes de la page (alert, confirm)

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alerte = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alerte.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        presenter(alerte, sinon: completionHandler)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alerte = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alerte.addAction(UIAlertAction(title: "Annuler", style: .cancel) { _ in completionHandler(false) })
        alerte.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        presenter(alerte, sinon: { completionHandler(false) })
    }

    // MARK: chargement, panne

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageAffichee = true
        panne.isHidden = true
        leverVoile()
        // « Agenda » touché sur un rappel : la page du rendez-vous est affichée, il part dans la fiche d'ajout de
        // Calendrier par le chemin du bouton « Agenda » de la fiche (flux.php?id=..., téléchargé puis lu)
        if let attente = agendaApres {
            agendaApres = nil
            if attente.navigation === navigation {
                Appli.journal.log("notification : agenda demandé")
                webView.load(URLRequest(url: attente.adresse))
            }
        }
        #if DEBUG
        diagnostic(webView)
        essai()
        #endif
    }

    #if DEBUG
    private var essaiFait = false, gesteFait = false

    /// Ce que les essais demandent à la page, en JavaScript : avant qu'elle s'ouvre (ESSAI_AVANT), puis une fois prête (ESSAI_GESTE, le corps d'une
    /// fonction asynchrone ; ce qu'elle rend va au journal). Par l'environnement : un argument de lancement se lirait comme une liste de réglages.
    private static func consigne(_ nom: String) -> String? {
        ProcessInfo.processInfo.environment[nom].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Un rendez-vous au format de flux.php (ac_ics), pour l'essai de l'ajout à Calendrier sans le serveur.
    private static let icsEssai = [
        "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//On sort (demo)//FR", "BEGIN:VEVENT",
        "UID:essai-1.onsorta.fr", "DTSTAMP:20261215T150429Z",
        "DTSTART:20261220T173000Z", "DTEND:20261220T190000Z",
        #"SUMMARY:Rendez-vous d’essai de l’appli iPhone\, avec un titre assez lon"#, " g pour être replié",
        #"LOCATION:Lieu d’essai\, Écully"#,
        #"DESCRIPTION:Fiche d’essai : accents\, virgules\, points-virgules \; et un"#,
        #" e ligne assez longue pour que le serveur la replie en plusieurs morceaux.\"#,
        #" n\nPlus d’informations : https://onsorta.fr/appli/\nSource : essai\,"#,
        "  relevé le 15/12/2026 à 10h00",
        "URL:https://onsorta.fr/appli/", "CATEGORIES:Culture", "END:VEVENT", "END:VCALENDAR",
    ].joined(separator: "\r\n") + "\r\n"

    /// Essais du simulateur, une fois la page affichée : -essai agenda:<id> ouvre l'ajout à Calendrier d'un rendez-vous,
    /// -essai partage la feuille de partage, -essai widget dessine les aperçus du widget. Absent des versions envoyées à Apple.
    private func essai() {
        guard !essaiFait, let consigne = UserDefaults.standard.string(forKey: "essai") else { return }
        essaiFait = true
        if consigne.hasPrefix("agenda:"),
           let id = String(consigne.dropFirst(7)).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://onsorta.fr/appli/flux.php?id=" + id) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                self.diagnosticReseau(id: id)
                self.web?.load(URLRequest(url: url))
            }
        } else if consigne == "agenda-local" {
            // un rendez-vous écrit comme flux.php l'écrit (lignes repliées, échappements), sans passer par le serveur
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                if let rdv = Ics.premierRendezVous(Self.icsEssai) {
                    Appli.journal.log("agenda local : \(rdv.titre, privacy: .public) | \(rdv.debut, privacy: .public) -> \(rdv.fin, privacy: .public) | journée \(rdv.journee) | \(rdv.lieu ?? "-", privacy: .public) | \(rdv.notes ?? "-", privacy: .public) | \(rdv.url?.absoluteString ?? "-", privacy: .public)")
                }
                let ouverte = AjoutAgenda.partage.presenter(ics: Self.icsEssai, depuis: self)
                Appli.journal.log("agenda local : fiche d'ajout \(ouverte ? "ouverte" : "non ouverte", privacy: .public)")
            }
        } else if consigne.hasPrefix("bouton-ouverte:") {
            // le bouton d'un rappel touché appli ouverte (appli fermée : -essai bouton:..., lu par AppDelegate)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                Notifications.partage.essaiBouton(String(consigne.dropFirst(15)))
            }
        } else if consigne == "ailleurs" {
            // un autre site ouvert dans l'appli, comme « Voir la fiche d'origine »
            if let url = URL(string: "https://www.example.com/") { ouvrirAilleurs(url) }
        } else if consigne == "widget" {
            #if DEBUG
            Task { await ApercuWidget.ecrire() }
            #endif
        } else if consigne == "partage" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                self.partager(texte: "On y va ?", adresse: Navigation.racine.absoluteString, titre: "On sort") { fait in
                    Appli.journal.log("essai du partage : \(fait ? "partagé" : "fermé", privacy: .public)")
                }
                Appli.journal.log("essai du partage : feuille demandée")
            }
        }
    }

    /// Ce que la page voit de l'appli, dans le journal (outils/simulateur.sh le lit), une fois prête : le choix des villes ouvert, ou son
    /// accueil dessiné. Au bout de vingt secondes, elle dit ce qu'elle a. Absent des versions envoyées à Apple : il nomme les villes choisies.
    private func diagnostic(_ web: WKWebView) {
        let code = """
        const choix = () => (document.querySelector('#d-villes') || {}).open === true;
        const prete = () => { const p = document.querySelector('#v-accueil > .pied');
          return choix() || (p && !p.hidden && !document.documentElement.classList.contains('ouvre')); };
        for (let i = 0; i < 200 && !prete(); i++) await new Promise(f => setTimeout(f, 100));
        return JSON.stringify({ titre: document.title, choix: choix(), choisies: JSON.parse(localStorage.getItem('sortir-appli-villes') || '[]'),
          villes: [...document.querySelectorAll('#bandes [data-bande]')].map(n => n.dataset.bande), pont: !!window.__onSortNatif,
          push: 'PushManager' in window, permission: window.Notification ? Notification.permission : null, installee: navigator.standalone === true,
          partage: typeof navigator.share, sw: 'serviceWorker' in navigator, controle: !!(navigator.serviceWorker && navigator.serviceWorker.controller),
          affiches: document.querySelectorAll('#v-accueil .affiche').length, fiche: (document.querySelector('#fiche') || {}).open === true,
          texte: getComputedStyle(document.documentElement).fontSize });
        """
        web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .page) { [weak self, weak web] resultat in
            switch resultat {
            case .success(let valeur): Appli.journal.log("page : \(String(describing: valeur), privacy: .public)")
            case .failure(let erreur): Appli.journal.error("page illisible : \(String(describing: erreur), privacy: .public)")
            }
            if let self = self, let web = web, !self.gesteFait, let geste = Self.consigne("ESSAI_GESTE") {
                self.gesteFait = true
                web.callAsyncJavaScript(geste, arguments: [:], in: nil, in: .page) { resultat in
                    switch resultat {
                    case .success(let valeur): Appli.journal.log("geste : \(String(describing: valeur), privacy: .public)")
                    case .failure(let erreur): Appli.journal.error("geste raté : \(String(describing: erreur), privacy: .public)")
                    }
                }
            }
        }
    }

    /// Ce que la page obtient du serveur par fetch, adresse par adresse.
    private func diagnosticReseau(id: String) {
        let code = """
        const essais = {};
        for (const [nom, u, o] of [['json', 'evenements.json', { cache: 'no-store' }],
            ['interets', 'api.php?quoi=interets', { cache: 'no-cache' }], ['cle', 'api.php?quoi=cle', { cache: 'no-store' }],
            ['flux', 'flux.php?id=' + id, { cache: 'no-store' }], ['flux-simple', 'flux.php?id=' + id, {}]]) {
          try { const r = await fetch(u, o); essais[nom] = r.status + ' ' + (r.headers.get('content-type') || ''); }
          catch (e) { essais[nom] = String(e); }
        }
        return JSON.stringify(essais);
        """
        web?.callAsyncJavaScript(code, arguments: ["id": id], in: nil, in: .page) { resultat in
            switch resultat {
            case .success(let valeur): Appli.journal.log("réseau : \(String(describing: valeur), privacy: .public)")
            case .failure(let erreur): Appli.journal.error("réseau : \(String(describing: erreur), privacy: .public)")
            }
        }
    }
    #endif

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        echec(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        echec(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    private func echec(_ erreur: Error) {
        let e = erreur as NSError
        // navigation arrêtée par l'appli (lien ouvert ailleurs, agenda) : rien à signaler
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && e.code == 102 { return }
        Appli.journal.error("page non chargée : \(e.domain, privacy: .public) \(e.code)")
        if !pageAffichee {
            leverVoile()
            panne.isHidden = false
            #if DEBUG
            // -essai reessayer : « Réessayer » touché vingt secondes plus tard, le temps que l'essai rende le réseau
            if UserDefaults.standard.string(forKey: "essai") == "reessayer" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self.reessayer() }
            }
            #endif
        }
    }

    private func reessayer() {
        panne.isHidden = true
        voile.alpha = 1
        voile.isHidden = false
        roue.startAnimating()
        guard let web = web else { return }
        if web.url == nil { web.load(URLRequest(url: Navigation.racine)) } else { web.reload() }
    }

    // MARK: écrans de l'appli

    private func preparerVoile() {
        voile.backgroundColor = UIColor(named: "FondLancement")
        voile.translatesAutoresizingMaskIntoConstraints = false
        let image = UIImageView(image: UIImage(named: "Lancement"))
        image.translatesAutoresizingMaskIntoConstraints = false
        roue.color = .white
        roue.hidesWhenStopped = true
        roue.translatesAutoresizingMaskIntoConstraints = false
        voile.addSubview(image)
        voile.addSubview(roue)
        view.addSubview(voile)
        NSLayoutConstraint.activate([
            voile.topAnchor.constraint(equalTo: view.topAnchor),
            voile.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            voile.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            voile.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            image.centerXAnchor.constraint(equalTo: voile.centerXAnchor),
            image.centerYAnchor.constraint(equalTo: voile.centerYAnchor),
            roue.centerXAnchor.constraint(equalTo: voile.centerXAnchor),
            roue.topAnchor.constraint(equalTo: image.bottomAnchor, constant: 28),
        ])
        // la page tarde : une roue sous l'icône
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self, !self.voile.isHidden else { return }
            self.roue.startAnimating()
        }
    }

    private func leverVoile() {
        guard !voile.isHidden else { return }
        roue.stopAnimating()
        UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseOut], animations: {
            self.voile.alpha = 0
        }, completion: { _ in
            self.voile.isHidden = true
        })
    }

    private func preparerPanne() {
        panne.isHidden = true
        panne.backgroundColor = UIColor(named: "FondPage")
        panne.translatesAutoresizingMaskIntoConstraints = false

        let symbole = UIImageView(image: UIImage(systemName: "wifi.slash"))
        symbole.tintColor = .secondaryLabel
        symbole.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)

        let titre = UILabel()
        titre.text = "Pas de connexion"
        let corps = UIFont.preferredFont(forTextStyle: .title2)
        titre.font = UIFont(descriptor: corps.fontDescriptor.withSymbolicTraits(.traitBold) ?? corps.fontDescriptor, size: 0)
        titre.adjustsFontForContentSizeCategory = true
        titre.textAlignment = .center

        let texte = UILabel()
        texte.text = "On sort a besoin d’Internet pour afficher l’agenda la première fois."
        texte.font = UIFont.preferredFont(forTextStyle: .body)
        texte.adjustsFontForContentSizeCategory = true
        texte.textColor = .secondaryLabel
        texte.numberOfLines = 0
        texte.textAlignment = .center

        var style = UIButton.Configuration.filled()
        style.title = "Réessayer"
        style.cornerStyle = .capsule
        style.baseBackgroundColor = UIColor(named: "AccentColor")
        let bouton = UIButton(configuration: style, primaryAction: UIAction { [weak self] _ in self?.reessayer() })

        let pile = UIStackView(arrangedSubviews: [symbole, titre, texte, bouton])
        pile.axis = .vertical
        pile.alignment = .center
        pile.spacing = 14
        pile.setCustomSpacing(26, after: texte)
        pile.translatesAutoresizingMaskIntoConstraints = false
        panne.addSubview(pile)
        view.addSubview(panne)
        NSLayoutConstraint.activate([
            panne.topAnchor.constraint(equalTo: view.topAnchor),
            panne.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            panne.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panne.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pile.centerYAnchor.constraint(equalTo: panne.centerYAnchor),
            pile.leadingAnchor.constraint(equalTo: panne.layoutMarginsGuide.leadingAnchor, constant: 16),
            pile.trailingAnchor.constraint(equalTo: panne.layoutMarginsGuide.trailingAnchor, constant: -16),
        ])
    }

    private func signaler(_ message: String) {
        let alerte = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alerte.addAction(UIAlertAction(title: "OK", style: .default))
        presenter(alerte)
    }

    // MARK: outils

    /// Présente par-dessus ce qui est déjà ouvert (feuille, Safari intégré...). Faux si rien ne peut s'afficher.
    @discardableResult
    static func presenterDessus(_ controleur: UIViewController, depuis base: UIViewController) -> Bool {
        var haut = base
        while let suivant = haut.presentedViewController { haut = suivant }
        guard !haut.isBeingDismissed, haut.viewIfLoaded?.window != nil else { return false }
        haut.present(controleur, animated: true)
        return true
    }

    private func presenter(_ controleur: UIViewController, sinon: (() -> Void)? = nil) {
        if !Self.presenterDessus(controleur, depuis: self) { sinon?() }
    }

    /// Une chaîne JavaScript sûre.
    private func litteral(_ texte: String) -> String {
        guard let donnees = try? JSONSerialization.data(withJSONObject: [texte]),
              let tableau = String(data: donnees, encoding: .utf8) else { return "\"\"" }
        return String(tableau.dropFirst().dropLast())
    }
}
