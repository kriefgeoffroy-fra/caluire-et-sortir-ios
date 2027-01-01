// Essai de App/pont.js hors de l'iPhone, avec Node : un faux canal natif (WKWebView), puis le parcours de la page.
//   1. Avec les notifications (l'appli a sa clé chez Apple) : autorisation, abonnement, memeCle, jeton changé par Apple, désabonnement, refus.
//   2. Sans elles (l'appli d'aujourd'hui) : ni Notification ni PushManager, même si le moteur les apporte, et aucun appel pour elles.
//   3. Dans les deux cas : partage, vibration, widget (son numéro, ses villes, les rappels qui changent), taille du texte.
// Usage : node outils/essai-pont.js App/pont.js
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');
const NUMERO = '0123456789abcdef'.repeat(2);
const brut = fs.readFileSync(process.argv[2], 'utf8');
for (const marque of ['__PERMISSION__', '__VERSION__', '__WIDGET__', '__TEXTE__', '__NOTIFICATIONS__']) assert.ok(brut.includes("'" + marque + "'"), marque + ' est dans pont.js');
const remplir = (notifications, texte) => {
  const s = brut.replaceAll('__PERMISSION__', 'default').replaceAll('__VERSION__', '1.0').replaceAll('__WIDGET__', NUMERO).replaceAll('__NOTIFICATIONS__', notifications);
  return texte === null ? s : s.replaceAll('__TEXTE__', texte);
};

// un faux iPhone : la page, et l'appli qui répond à ses appels
function iphone(source, plus = {}) {
  const t = { journal: [], appels: [], jeton: null, ancien: null, villes: null };
  const reponses = {
    'notifications.autoriser': () => ({ permission: 'granted' }),
    'notifications.jeton': m => {
      if (m.demander && !t.jeton) t.jeton = 'ab'.repeat(32);
      if (!t.jeton) return {};
      const r = { endpoint: 'apns:developpement:' + t.jeton };
      if (t.ancien) r.ancien = t.ancien;
      return r;
    },
    'notifications.renouvele': () => { t.ancien = null; return { ok: true }; },
    'notifications.oublier': () => { t.jeton = null; return { ok: true }; },
    'partager': m => ({ partage: m.texte.length > 0 }),
    'vibrer': () => ({ ok: true }),
    'widget.recharger': () => ({ ok: true }),
    'widget.villes': m => { t.villes = [...m.villes]; return { ok: true }; },
  };
  function ServiceWorkerRegistration() {}
  // la racine de la page : sa taille de texte vaut 16 px tant que personne ne l'a changée
  t.racine = { classList: { add: c => t.journal.push('classe ' + c) }, style: { fontSize: '' } };
  function Event(type) { this.type = type; }
  const w = {
    console, DOMException, Promise, JSON, Object, String, TypeError, Uint8Array, Math, Number, parseFloat, Event, setTimeout,
    document: { documentElement: t.racine },
    getComputedStyle: el => ({ fontSize: (el.style.fontSize ? 16 * parseFloat(el.style.fontSize) / 100 : 16) + 'px' }),
    dispatchEvent: e => { t.journal.push('evenement ' + e.type); return true; },
    navigator: { serviceWorker: { ready: Promise.resolve(new ServiceWorkerRegistration()) } },
    ServiceWorkerRegistration,
    fetch: async (url, opts) => { t.appels.push([url, JSON.parse(opts.body)]); return { json: async () => ({ ok: true }) }; },
    ...plus,
  };
  w.window = w;
  w.webkit = { messageHandlers: { natif: { postMessage: m => { t.journal.push(m.action); return Promise.resolve(reponses[m.action](m)); } } } };
  t.w = vm.createContext(w);
  t.lancer = () => vm.runInContext(source, w);
  t.fois = quoi => t.journal.filter(x => x === quoi).length;
  t.lancer();
  return t;
}

async function communs(t, quoi) {
  const { w, racine } = t;
  assert.strictEqual(w.navigator.standalone, true, quoi + ' : standalone');
  assert.strictEqual(w.__caluireNatif, undefined, quoi + ' : ce n’est pas le pont de Caluire-et-Sortir');
  // partage, vibration
  await w.navigator.share({ title: 'T', text: 'On y va ?', url: 'https://onsorta.fr/appli/?e=x' });
  await assert.rejects(w.navigator.share({ title: 'T' }), e => e.name === 'AbortError');
  assert.strictEqual(w.navigator.vibrate(12), true);
  // le widget : son numéro, l'appel quand les rappels changent, et les villes choisies
  assert.strictEqual(w.__onSortNatif.plateforme, 'ios');
  assert.strictEqual(w.__onSortNatif.widget, NUMERO, quoi + ' : numéro du widget');
  const avant = t.fois('widget.recharger');
  w.__onSortNatif.widgetChange();
  await Promise.resolve();
  assert.strictEqual(t.fois('widget.recharger'), avant + 1, quoi + ' : widget.recharger');
  w.__onSortNatif.villes(['ecully', 'rillieux-la-pape']);
  await Promise.resolve();
  assert.deepStrictEqual(t.villes, ['ecully', 'rillieux-la-pape'], quoi + ' : les villes arrivent au widget, dans l’ordre');
  // la taille du texte de l'iPhone : posée sur la racine dès l'injection, la page prévenue ; puis changée dans les Réglages
  assert.strictEqual(racine.style.fontSize, '135%', quoi + ' : taille du texte à l’injection');
  assert.strictEqual(t.fois('evenement resize'), 1, quoi + ' : la page est prévenue');
  w.__onSortNatif.texte(200);
  assert.strictEqual(racine.style.fontSize, '200%');
  w.__onSortNatif.texte(100);
  assert.strictEqual(racine.style.fontSize, '', quoi + ' : au réglage d’origine, la racine reprend sa taille');
  for (const faux of ['abc', 0, 1000, null, undefined]) w.__onSortNatif.texte(faux);
  assert.strictEqual(racine.style.fontSize, '', quoi + ' : une valeur illisible ne change rien');
  assert.strictEqual(t.fois('evenement resize'), 3);
  // une seconde injection (page rechargée dans le même document) ne refait rien
  t.lancer();
  assert.strictEqual(racine.style.fontSize, '');
}

(async () => {
  // l'iPhone est réglé sur un texte agrandi de 35 %
  const t = iphone(remplir('oui', '135')), { w } = t;
  assert.ok('PushManager' in w && 'Notification' in w && 'serviceWorker' in w.navigator, 'pushPossible');
  assert.strictEqual(w.Notification.permission, 'default');
  assert.strictEqual(await w.Notification.requestPermission(), 'granted');
  assert.strictEqual(w.Notification.permission, 'granted');
  const reg = await w.navigator.serviceWorker.ready;
  assert.strictEqual(await reg.pushManager.getSubscription(), null, 'pas encore abonné');
  const cle = new Uint8Array([4, 1, 2, 3]);
  const sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: cle });
  assert.strictEqual(sub.endpoint, 'apns:developpement:' + 'ab'.repeat(32));
  assert.deepStrictEqual(JSON.parse(JSON.stringify(sub.toJSON())), { endpoint: sub.endpoint, expirationTime: null, keys: {} });
  // memeCle de la page
  const a = new Uint8Array(sub.options && sub.options.applicationServerKey);
  assert.ok(a.length === cle.length && a.every((x, i) => x === cle[i]), 'memeCle');
  // au rechargement : l'abonnement est retrouvé, sans clé (memeCle répond vrai)
  assert.strictEqual((await reg.pushManager.getSubscription()).endpoint, sub.endpoint);
  // jeton changé par Apple : renouveler part au serveur, puis l'appli oublie l'ancienne adresse
  t.ancien = sub.endpoint; t.jeton = 'cd'.repeat(32);
  const nouveau = await reg.pushManager.getSubscription();
  assert.strictEqual(nouveau.endpoint, 'apns:developpement:' + 'cd'.repeat(32));
  assert.deepStrictEqual(t.appels, [['api.php', { quoi: 'renouveler', ancien: 'apns:developpement:' + 'ab'.repeat(32), abonnement: { endpoint: nouveau.endpoint, expirationTime: null, keys: {} } }]]);
  assert.strictEqual(t.ancien, null, 'ancienne adresse oubliée');
  await reg.pushManager.getSubscription();
  assert.strictEqual(t.appels.length, 1, 'pas de second renouvellement');
  assert.strictEqual(await nouveau.unsubscribe(), true);
  assert.strictEqual(await reg.pushManager.getSubscription(), null);
  // refus : subscribe sans autorisation
  w.__onSortNatif.permission('denied');
  await assert.rejects(reg.pushManager.subscribe({}), e => e.name === 'NotAllowedError');
  assert.throws(() => new w.Notification('x'), TypeError);
  await communs(t, 'avec notifications');

  // sans clé chez Apple : rien à demander, rien à refuser. Un moteur qui apporterait les siennes ne change rien
  const s = iphone(remplir('non', '135'), { Notification: function () {}, PushManager: function () {} });
  assert.ok(!('Notification' in s.w) && !('PushManager' in s.w), 'sans notifications, la page ne croit pas en avoir');
  assert.strictEqual((await s.w.navigator.serviceWorker.ready).pushManager, undefined);
  s.w.__onSortNatif.permission('granted');   // l'appli le dit à chaque retour au premier plan : sans effet
  await communs(s, 'sans notifications');
  assert.ok(!s.journal.some(x => x.startsWith('notifications.')), 'et l’appli n’en entend pas parler');

  // un moteur qui applique lui-même le réglage du téléphone (racine déjà agrandie à l'arrivée) : l'appli n'y touche pas
  const double = iphone(remplir('non', '135'), { getComputedStyle: () => ({ fontSize: '21.6px' }) });
  double.w.__onSortNatif.texte(150);
  assert.strictEqual(double.racine.style.fontSize, '', 'pas de double agrandissement');
  // sans taille donnée par l'appli : la marque n'est pas un nombre, rien ne bouge
  assert.strictEqual(iphone(remplir('non', null)).racine.style.fontSize, '', 'marque __TEXTE__ non remplacée');
  console.log('pont.js : tous les essais passent, avec et sans notifications');
})().catch(e => { console.error('ÉCHEC', e); process.exit(1); });
