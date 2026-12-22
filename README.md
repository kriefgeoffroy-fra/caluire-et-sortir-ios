# Caluire-et-Sortir pour iPhone

L'appli iPhone de https://caluire-et-sortir.fr/, l'agenda des sorties de Caluire-et-Cuire : la page du site en plein écran, avec autour ce que l'iPhone sait faire et que le navigateur ne fait pas. La page se met à jour comme le site, sans nouvelle version de l'appli. Paquet `fr.caluireetsortir.app` ; iPhone seulement, iOS 17 ou plus récent.

## Ce que l'appli ajoute à la page

- Notifications passées par Apple (APNs). La page s'abonne comme dans un navigateur : `App/pont.js` lui donne `Notification` et `PushManager`, branchés sur l'iPhone. L'adresse de l'abonnement est `apns:<environnement>:<jeton>` (production pour TestFlight et l'App Store, developpement pour le simulateur) ; le serveur du site l'enverra par Apple au lieu du Web Push. Un jeton changé par Apple repart au serveur (`quoi: renouveler`) au passage suivant de la page.
- Agenda du téléphone : le bouton « Agenda » d'une fiche ouvre `flux.php?id=...` ; l'appli lit le rendez-vous et ouvre la fiche d'ajout de Calendrier, déjà remplie (`App/AjoutAgenda.swift`), sans demander l'accès à l'agenda. L'abonnement à tout l'agenda part dans Calendrier par webcal.
- Partage de l'iPhone pour « Inviter un ami », retour haptique sur la cloche.
- Les autres sites s'ouvrent dans Safari par-dessus l'appli ; un itinéraire, dans l'appli de cartes ; téléphone et mail, dans leurs applis.
- Écran de lancement bleu avec l'icône ; écran « Pas de connexion » avec « Réessayer » si la page n'a jamais pu s'ouvrir.
- Le service worker de la page tourne dans l'appli, parce que le site est déclaré domaine de l'appli (`WKAppBoundDomains` dans `App/Info.plist`).
- Adresse `caluireetsortir://ouvrir?chemin=/?onglet=agenda` : ouvre une adresse du site dans l'appli.
- Liens universels : un lien reçu vers `https://caluire-et-sortir.fr/` (la page, ou un rendez-vous avec `?e=...`) s'ouvre dans l'appli installée, plus dans Safari. Le site nomme l'appli dans `/.well-known/apple-app-site-association` ; l'appli nomme le site dans ses domaines associés (`App/CaluireEtSortir.entitlements`).
- La taille du texte réglée sur l'iPhone (Réglages, « Taille du texte ») : Safari ne la donne pas aux pages. L'appli la passe à la sienne, de 100 à 200 % de la taille ordinaire (un réglage plus petit ne rapetisse rien) (`Appli.tailleTexte`, puis `App/pont.js`, qui la pose sur la racine de la page), et la suit quand elle change.
- Le widget de l'écran d'accueil (dossier `Widget`, extension WidgetKit, petit, moyen et grand) : les rendez-vous du jour, puis les rappels. Il lit `widget.json` et `api.php?quoi=widget&id=` ; le numéro du widget, tiré au hasard une fois, est gardé dans le groupe d'applis `group.fr.caluireetsortir.app` et donné à la page par `pont.js`, qui le relie à l'abonnement aux notifications. L'appli refait le widget quand on la quitte et quand une cloche change (`widget.recharger`). Le même dessin que l'onglet Widget de la page, qui n'existe que dans les applis.

L'appli ne contacte que caluire-et-sortir.fr ; elle ne lit ni l'agenda, ni les contacts, ni la position. Manifestes de confidentialité : `App/PrivacyInfo.xcprivacy` et `Widget/PrivacyInfo.xcprivacy`. Ils déclarent ce que le site garde quand on active les notifications (l'adresse technique de l'appareil et le numéro du widget, les rappels et les réglages), et ce que le formulaire « Une idée, un bug ? » envoie (le message, l'adresse mail si elle est donnée) : pour faire marcher l'appli, jamais pour du suivi publicitaire.

## Fabriquer

- Le projet Xcode se fait avec XcodeGen (`xcodegen generate`, d'après `project.yml`) ; il ne se garde pas.
- L'action « Appli iPhone (simulateur) » (`.github/workflows/appli-iphone.yml`) tourne à chaque changement de l'appli : essai du pont avec Node (`node outils/essai-pont.js App/pont.js`), Xcode 26 ou plus (exigé par Apple depuis le 28/04/2026), XcodeGen épinglé avec son empreinte, fabrication pour le simulateur, essai dans un iPhone 6,9 pouces réglé en français et à l'heure de Paris (`outils/simulateur.sh`), une capture par onglet, la fiche d'ajout à Calendrier, la feuille de partage, les aperçus du widget (`-essai widget` : l'appli le dessine elle-même dans ses trois tailles, en clair et en sombre, `widget-*.png`) la taille du texte de l'iPhone passée à la page (deux réglages, l'essai échoue si la page ne suit pas) et le mode sombre, journal de l'appli. Chaque capture attend la ligne du journal qui annonce son écran. Captures et journaux partent sur la branche `captures`, même quand une étape échoue. Quand les Mac Apple Silicon de GitHub manquent, l'action se lance à la main sur `macos-15-intel` (choix « machine »).
- Rien de signé ici : la fabrication pour TestFlight et l'App Store se fait ailleurs, avec les clés d'Apple. Aucune clé ni aucun mot de passe dans ce dépôt.
