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

L'appli ne contacte que caluire-et-sortir.fr ; elle ne lit ni l'agenda, ni les contacts, ni la position. Manifeste de confidentialité : `App/PrivacyInfo.xcprivacy`.

## Fabriquer

- Le projet Xcode se fait avec XcodeGen (`xcodegen generate`, d'après `project.yml`) ; il ne se garde pas.
- L'action « Appli iPhone (simulateur) » (`.github/workflows/appli-iphone.yml`) tourne à chaque changement de l'appli : essai du pont avec Node (`node outils/essai-pont.js App/pont.js`), Xcode 26 ou plus (exigé par Apple depuis le 28/04/2026), XcodeGen épinglé avec son empreinte, fabrication pour le simulateur, essai dans un iPhone 6,9 pouces réglé en français et à l'heure de Paris (`outils/simulateur.sh`), une capture par onglet, la fiche d'ajout à Calendrier, la feuille de partage et le mode sombre, journal de l'appli. Chaque capture attend la ligne du journal qui annonce son écran. Captures et journaux partent sur la branche `captures`, même quand une étape échoue. Quand les Mac Apple Silicon de GitHub manquent, l'action se lance à la main sur `macos-15-intel` (choix « machine »).
- Rien de signé ici : la fabrication pour TestFlight et l'App Store se fait ailleurs, avec les clés d'Apple. Aucune clé ni aucun mot de passe dans ce dépôt.
