/*
 * « On sort » dans l'appli iPhone : ce que la page attend d'un navigateur, branché sur l'iPhone.
 * Injecté par VueAgenda.swift au début de chaque chargement de la page principale du site, avant ses scripts.
 *
 * - Notifications : la page s'abonne comme dans un navigateur (Notification, PushManager), sans changer son code.
 *   L'abonnement porte l'adresse « apns:<environnement>:<jeton> » : api.php reconnaît ces adresses et envoie par Apple.
 *   Tant que l'appli n'a pas sa clé chez Apple (NotificationsApple, dans Info.plist), ni l'un ni l'autre n'est là : la page
 *   dit d'elle-même que cet appareil ne reçoit pas de notifications, et propose l'agenda.
 * - navigator.standalone vaut true : la page se sait installée et ne propose pas de l'installer.
 * - navigator.share et navigator.vibrate, s'ils manquent : le partage et le retour haptique de l'iPhone.
 * - Le widget de l'écran d'accueil : son numéro (la page le relie à l'abonnement aux notifications, pour qu'il affiche
 *   les rappels), et widgetChange(), que la page appelle quand les rappels changent : le widget se refait. villes(liste) :
 *   celles que l'on a choisies, à l'ouverture puis à chaque changement ; le widget ne montre qu'elles.
 * - La taille du texte réglée sur l'iPhone (Réglages, « Taille du texte ») : Safari ne la donne pas aux pages. L'appli
 *   la passe ici en pourcentage de la taille ordinaire, posée sur la racine de la page, dont les tailles sont en rem.
 * L'appli remplace __PERMISSION__ (default, granted ou denied), __NOTIFICATIONS__ (oui ou non), __VERSION__, __WIDGET__ et
 * __TEXTE__ (100 au réglage d'origine) avant l'injection.
 */
(function () {
  'use strict';
  if (window.__onSortNatif) return;
  var canal = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.natif;
  if (!canal) return;

  function appel(action, donnees) {
    var message = { action: action };
    if (donnees) {
      for (var k in donnees) {
        if (Object.prototype.hasOwnProperty.call(donnees, k)) message[k] = donnees[k];
      }
    }
    return canal.postMessage(message);
  }

  var etat = { permission: '__PERMISSION__', cle: null };

  // La taille du texte : un pourcentage sur la racine, et la page relit sa mise en page (elle écoute « resize »).
  // Si le moteur applique un jour lui-même le réglage (balise text-scale de la page), la racine ne mesure plus 16 px à
  // l'arrivée : l'appli n'y touche pas, pour ne pas agrandir deux fois.
  var texte = { pose: false };
  function tailleTexte(p) {
    p = Math.round(Number(p));
    if (!(p >= 50 && p <= 300)) return;
    try {
      var racine = document.documentElement;
      if (!texte.pose && Math.abs(parseFloat(getComputedStyle(racine).fontSize) - 16) > 0.5) return;
      texte.pose = true;
      racine.style.fontSize = p === 100 ? '' : p + '%';
      window.dispatchEvent(new Event('resize'));
    } catch (e) { /* rien */ }
  }

  window.__onSortNatif = {
    plateforme: 'ios',
    version: '__VERSION__',
    widget: '__WIDGET__',
    widgetChange: function () { appel('widget.recharger').catch(function () { /* rien */ }); },
    villes: function (l) { appel('widget.villes', { villes: l }).catch(function () { /* rien */ }); },
    // l'appli revient au premier plan : les notifications ont pu changer dans les Réglages
    permission: function (p) { etat.permission = p; },
    // la taille du texte a changé dans les Réglages
    texte: tailleTexte
  };
  try { document.documentElement.classList.add('appli-ios'); } catch (e) { /* rien */ }
  tailleTexte('__TEXTE__');

  // l'appli tient lieu d'installation
  try {
    Object.defineProperty(navigator, 'standalone', { get: function () { return true; }, configurable: true });
  } catch (e) { /* rien */ }

  if ('__NOTIFICATIONS__' === 'oui') brancherNotifications();
  else sansNotifications();

  // ni l'un ni l'autre : la page sait quoi en dire (pushPossible)
  function sansNotifications() {
    ['Notification', 'PushManager'].forEach(function (n) { try { delete window[n]; } catch (e) { /* rien */ } });
  }

  function brancherNotifications() {
    /* ---------- Notification ---------- */
    function Notification() { throw new TypeError('Illegal constructor'); }
    Object.defineProperty(Notification, 'permission', { get: function () { return etat.permission; }, enumerable: true });
    Notification.requestPermission = function (rappel) {
      return appel('notifications.autoriser').then(function (r) {
        etat.permission = (r && r.permission) || 'default';
        if (typeof rappel === 'function') rappel(etat.permission);
        return etat.permission;
      });
    };
    try {
      Object.defineProperty(window, 'Notification', { value: Notification, configurable: true, writable: true });
    } catch (e) { window.Notification = Notification; }

    /* ---------- PushManager ---------- */
    function PushManager() { throw new TypeError('Illegal constructor'); }
    PushManager.supportedContentEncodings = ['aes128gcm'];
    try {
      Object.defineProperty(window, 'PushManager', { value: PushManager, configurable: true, writable: true });
    } catch (e) { window.PushManager = PushManager; }

    function abonnement(r) {
      if (!r || !r.endpoint) return null;
      var endpoint = r.endpoint;
      return {
        endpoint: endpoint,
        expirationTime: null,
        options: { userVisibleOnly: true, applicationServerKey: etat.cle },
        getKey: function () { return null; },
        toJSON: function () { return { endpoint: endpoint, expirationTime: null, keys: {} }; },
        unsubscribe: function () { return appel('notifications.oublier').then(function () { return true; }); }
      };
    }

    // Apple a changé le jeton depuis le dernier passage : le serveur reprend l'abonné sous sa nouvelle adresse.
    // Sans réseau, l'ancienne adresse reste notée dans l'appli et repart au passage suivant.
    function renouveler(r) {
      if (!r || !r.endpoint || !r.ancien) return Promise.resolve(r);
      return fetch('api.php', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({ quoi: 'renouveler', ancien: r.ancien, abonnement: { endpoint: r.endpoint, expirationTime: null, keys: {} } })
      }).then(function (rep) { return rep.json(); })
        .then(function (j) { if (j) return appel('notifications.renouvele'); })
        .catch(function () { /* au prochain passage */ })
        .then(function () { return r; });
    }

    var gestionnaire = {
      getSubscription: function () {
        return appel('notifications.jeton', { demander: false }).then(renouveler).then(abonnement);
      },
      subscribe: function (options) {
        if (etat.permission !== 'granted') {
          return Promise.reject(new DOMException('Les notifications ne sont pas autorisées.', 'NotAllowedError'));
        }
        etat.cle = (options && options.applicationServerKey) || null;
        return appel('notifications.jeton', { demander: true }).then(renouveler).then(function (r) {
          if (!r || !r.endpoint) throw new DOMException((r && r.erreur) || 'Abonnement impossible.', 'AbortError');
          return abonnement(r);
        });
      },
      permissionState: function () {
        return Promise.resolve(etat.permission === 'default' ? 'prompt' : etat.permission);
      }
    };
    if (window.ServiceWorkerRegistration && window.ServiceWorkerRegistration.prototype) {
      try {
        Object.defineProperty(window.ServiceWorkerRegistration.prototype, 'pushManager', {
          get: function () { return gestionnaire; }, configurable: true
        });
      } catch (e) { /* rien */ }
    }
  }

  /* ---------- partage et vibration ---------- */
  if (!navigator.share) {
    navigator.share = function (d) {
      d = d || {};
      return appel('partager', { titre: String(d.title || ''), texte: String(d.text || ''), url: String(d.url || '') })
        .then(function (r) { if (!r || !r.partage) throw new DOMException('Partage annulé.', 'AbortError'); });
    };
    if (!navigator.canShare) navigator.canShare = function () { return true; };
  }
  if (!navigator.vibrate) {
    navigator.vibrate = function () { appel('vibrer').catch(function () { /* rien */ }); return true; };
  }
})();
