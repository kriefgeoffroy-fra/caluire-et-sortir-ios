// Essai de App/pont.js hors de l'iPhone, avec Node : un faux canal natif (WKWebView), puis le parcours de la page
// (autorisation, abonnement, memeCle, jeton changé par Apple, partage, désabonnement, refus, widget).
// Usage : node outils/essai-pont.js App/pont.js
const fs = require('fs');
const vm = require('vm');
const NUMERO = '0123456789abcdef'.repeat(2);
const source = fs.readFileSync(process.argv[2], 'utf8').replaceAll('__PERMISSION__', 'default').replaceAll('__VERSION__', '1.0')
  .replaceAll('__WIDGET__', NUMERO);
const journal = [];
let jeton = null, ancien = null;
const reponses = {
  'notifications.autoriser': () => ({ permission: 'granted' }),
  'notifications.jeton': m => {
    if (m.demander && !jeton) jeton = 'ab'.repeat(32);
    if (!jeton) return {};
    const r = { endpoint: 'apns:developpement:' + jeton };
    if (ancien) r.ancien = ancien;
    return r;
  },
  'notifications.renouvele': () => { ancien = null; return { ok: true }; },
  'notifications.oublier': () => { jeton = null; return { ok: true }; },
  'partager': m => ({ partage: m.texte.length > 0 }),
  'vibrer': () => ({ ok: true }),
  'widget.recharger': () => ({ ok: true }),
};
function ServiceWorkerRegistration() {}
const appels = [];
const contexte = {
  console, DOMException, Promise, JSON, Object, String, TypeError, Uint8Array,
  document: { documentElement: { classList: { add: c => journal.push('classe ' + c) } } },
  navigator: { serviceWorker: { ready: Promise.resolve(new ServiceWorkerRegistration()) } },
  ServiceWorkerRegistration,
  fetch: async (url, opts) => { appels.push([url, JSON.parse(opts.body)]); return { json: async () => ({ ok: true }) }; },
};
contexte.window = contexte;
contexte.webkit = { messageHandlers: { natif: { postMessage: m => { journal.push(m.action); return Promise.resolve(reponses[m.action](m)); } } } };
vm.createContext(contexte);
vm.runInContext(source, contexte);
const w = contexte;
const assert = require('assert');
(async () => {
  assert.strictEqual(w.navigator.standalone, true, 'standalone');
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
  const k = sub.options && sub.options.applicationServerKey;
  const a = new Uint8Array(k);
  assert.ok(a.length === cle.length && a.every((x, i) => x === cle[i]), 'memeCle');
  // au rechargement : l'abonnement est retrouvé, sans clé (memeCle répond vrai)
  const retrouve = await reg.pushManager.getSubscription();
  assert.strictEqual(retrouve.endpoint, sub.endpoint);
  // jeton changé par Apple : renouveler part au serveur, puis l'appli oublie l'ancienne adresse
  ancien = sub.endpoint; jeton = 'cd'.repeat(32);
  const nouveau = await reg.pushManager.getSubscription();
  assert.strictEqual(nouveau.endpoint, 'apns:developpement:' + 'cd'.repeat(32));
  assert.strictEqual(appels.length, 1);
  assert.strictEqual(appels[0][0], 'api.php');
  assert.deepStrictEqual(appels[0][1], { quoi: 'renouveler', ancien: 'apns:developpement:' + 'ab'.repeat(32), abonnement: { endpoint: nouveau.endpoint, expirationTime: null, keys: {} } });
  assert.strictEqual(ancien, null, 'ancienne adresse oubliée');
  await reg.pushManager.getSubscription();
  assert.strictEqual(appels.length, 1, 'pas de second renouvellement');
  // partage, vibration, désabonnement
  await w.navigator.share({ title: 'T', text: 'On y va ?', url: 'https://caluire-et-sortir.fr/?e=x' });
  await assert.rejects(w.navigator.share({ title: 'T' }), e => e.name === 'AbortError');
  assert.strictEqual(w.navigator.vibrate(12), true);
  assert.strictEqual(await nouveau.unsubscribe(), true);
  assert.strictEqual(await reg.pushManager.getSubscription(), null);
  // refus : subscribe sans autorisation
  w.__caluireNatif.permission('denied');
  await assert.rejects(reg.pushManager.subscribe({}), e => e.name === 'NotAllowedError');
  assert.throws(() => new w.Notification('x'), TypeError);
  // le widget : le numéro que la page relie à l'abonnement, et l'appel quand les rappels changent
  assert.strictEqual(w.__caluireNatif.plateforme, 'ios');
  assert.ok(/^[0-9a-f]{32}$/.test(w.__caluireNatif.widget) && w.__caluireNatif.widget === NUMERO, 'numéro du widget');
  const avant = journal.filter(x => x === 'widget.recharger').length;
  w.__caluireNatif.widgetChange();
  await Promise.resolve();
  assert.strictEqual(journal.filter(x => x === 'widget.recharger').length, avant + 1, 'widget.recharger');
  // une seconde injection (page rechargée dans le même document) ne refait rien
  vm.runInContext(source, contexte);
  console.log('pont.js : tous les essais passent ;', journal.length, 'appels au canal natif');
})().catch(e => { console.error('ÉCHEC', e); process.exit(1); });
