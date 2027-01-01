#!/usr/bin/env python3
"""Les écrans de l'appli iPhone « On sort » pour les images de sa fiche App Store, pris dans l'iPhone simulé (iphone.sh, à côté) : les scènes de
scenes.json. « 2-affiche » est l'affiche à la une vue en entier, qui sort du téléphone dans l'image 2. De vrais écrans, avec les rendez-vous en
ligne ; seule l'heure se choisit (« quand »), pour montrer un vendredi soir ou des lieux ouverts. Ni affiche de film, qui est à son distributeur,
ni photo d'artiste : une licence libre règle le droit du photographe, pas celui de la personne que l'on voit dans une publicité.

Une scène ouvre l'appli par ses arguments d'essai (VueAgenda.swift), joue ses gestes dans la page, et prend l'écran. Celle du widget (« onglet » :
widget) le pose pour de bon sur l'écran d'accueil, comme avec un doigt (au-doigt/AuDoigt.swift, testImage) : il y montre les rendez-vous du jour
de la scène, tirés de l'agenda en ligne comme le serveur les tire (lib/widget.php), et l'horloge du Mac est mise à ce jour le temps de la photo.
Sur une machine de GitHub, donc, pas sur un Mac à soi.

Clés d'une scène : nom ; villes (aucune : le premier lancement, et son choix des villes) ; prendre, les villes à toucher avant la photo ; q, ajouté
à l'adresse (« ?e=<identifiant> » ouvre une fiche) ; onglet ; theme, et sauf, pour « Tout sauf » lui ; jour ; filtre, dans les lieux ; une, un mot
du titre d'une affiche à mettre devant ; haut, descendre d'autant de points ; quand (« 2027-01-15T17:30 »).

Usage : outils/captures.py FABRICATION SORTIE [NOM ...], depuis le dossier du projet, après xcodegen generate --spec au-doigt.yml et
xcodebuild build-for-testing -scheme AuDoigt -derivedDataPath FABRICATION. NOM : ces scènes-là seulement.
"""
import contextlib
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import time

ICI = os.path.dirname(os.path.abspath(__file__))
PAQUET, SITE = 'fr.onsorta.app', 'https://onsorta.fr/appli/'
PHOTOS = '/tmp/on-sort-au-doigt'

HORLOGE = "(() => { const V = Date, ecart = V.parse('%s') - V.now(); class D extends V { constructor(...a) { a.length ? super(...a) : super(V.now() + ecart); } static now() { return V.now() + ecart; } } window.Date = D; })();"
OUTILS = """const pause = ms => new Promise(f => setTimeout(f, ms));
const attendre = async (vrai, quoi) => { for (let i = 0; i < 200; i++) { if (vrai()) return; await pause(100); } throw new Error('jamais vu : ' + quoi); };
const toucher = async s => { await attendre(() => document.querySelector(s), s); document.querySelector(s).click(); };
"""
DEVANT = """{ const carte = [...document.querySelectorAll('#v-accueil .affiche')].find(a => a.innerText.includes(%s));
  if (!carte) throw new Error('pas à la une : ' + %s);
  let p = carte.parentElement;
  while (p && !(p.scrollWidth > p.clientWidth + 4 && getComputedStyle(p).overflowX !== 'visible')) p = p.parentElement;
  const marge = parseFloat(getComputedStyle(p).scrollPaddingLeft) || parseFloat(getComputedStyle(p).paddingLeft) || 0;
  p.scrollTo({ left: p.scrollLeft + carte.getBoundingClientRect().left - p.getBoundingClientRect().left - marge, behavior: 'instant' }); }"""


def simctl(*a, **k):
    return subprocess.run(['xcrun', 'simctl', *a], text=True, capture_output=True, **k)


# ---------- le widget d'un jour choisi ----------

def du_widget(e, noms):
    """Un rendez-vous tel que widget.json l'écrit (ac_widget_ev, et ac_widget_situe pour plusieurs villes)."""
    horaire = not e.get('journee') and len(e['debut']) > 10
    fin = e.get('fin') or ''
    if len(fin) > 10:
        fin = fin[:16]
    elif not horaire or fin:
        fin = (fin or e['debut'])[:10] + 'T23:59'
    else:
        duree = datetime.timedelta(minutes=120 if 'sport' in e.get('themes', []) else 90)
        fin = (datetime.datetime.fromisoformat(e['debut'][:16]) + duree).strftime('%Y-%m-%dT%H:%M')
    lieu, chez, villes = (e.get('lieu') or '').split(',')[0].strip(), noms.get(e['v'], ''), [v for v in e.get('villes') or [e['v']] if v in noms]
    if len(villes) > 1 and chez not in lieu:   # « Ciné-Rillieux » dit déjà Rillieux
        lieu = f'{lieu}, {chez}'.lstrip(', ')
    return {'id': e['id'], 'titre': e['titre'], 'debut': e['debut'][:16], 'fin': fin, **({'lieu': lieu} if lieu else {}), **({'theme': e['themes'][0]} if e.get('themes') else {}),
            **({} if horaire else {'journee': True}), **({'annule': True} if e.get('annule') else {}), **({'retire': True} if e.get('retire') else {}), 'villes': villes}


def widget_du_jour(evenements, villes, jour):
    """widget.json tel que le site l'écrira ce jour-là, pour ce jour et les deux suivants (ac_widget_public). Sans ses deux détails : vingt rendez-vous par
    ville au plus, et l'exposition d'une mairie fermée, qui n'y est pas."""
    noms, jours = {v['cle']: v['nom'] for v in villes}, {}
    for k in range(3):
        j = (datetime.date.fromisoformat(jour) + datetime.timedelta(days=k)).isoformat()
        horaires, journee = [], []
        for e in evenements:
            debut, fin = e['debut'][:10], (e.get('fin') or e['debut'])[:10]
            if e.get('film') or e.get('commune') or debut > j or fin < j:
                continue
            (horaires if not e.get('journee') and len(e['debut']) > 10 and fin == debut else journee).append(e)
        horaires.sort(key=lambda e: e['debut'])
        jours[j] = {'horaires': [du_widget(e, noms) for e in horaires], 'journee': [du_widget(e, noms) for e in journee]}
    return {'version': 1, 'villes': villes, 'jours': jours}


def en_ligne(nom):
    r = subprocess.run(['curl', '-sSf', '--compressed', '--max-time', '60', SITE + nom], capture_output=True, check=True)
    return json.loads(r.stdout)


@contextlib.contextmanager
def a_l_heure(quand):
    """L'horloge du Mac, que l'iPhone simulé suit, mise à cette heure-là, puis rendue, le temps passé compris."""
    vraie, marche = time.time(), time.monotonic()
    subprocess.run(['sudo', 'systemsetup', '-setusingnetworktime', 'off'], capture_output=True)
    subprocess.run(['sudo', 'launchctl', 'bootout', 'system/com.apple.timed'], capture_output=True)
    subprocess.run(['sudo', 'date', datetime.datetime.fromisoformat(quand).strftime('%m%d%H%M%Y')], check=True, stdout=subprocess.DEVNULL)
    try:
        yield
    finally:
        subprocess.run(['sudo', 'date', '-u', time.strftime('%m%d%H%M%Y.%S', time.gmtime(vraie + time.monotonic() - marche))], check=True, stdout=subprocess.DEVNULL)


# ---------- les écrans ----------

def gestes(s):
    """Ce que la scène fait dans la page une fois prête, en JavaScript (ESSAI_GESTE)."""
    J = json.dumps
    pas = ['await pause(2500);']
    for v in s.get('prendre', []):
        pas.append(f"await toucher({J(f'[data-bande={J(v)}] .b-touche')}); await pause(900);")
    if s.get('q', '').startswith('?e='):
        pas.append("await attendre(() => (document.querySelector('#fiche') || {}).open, 'la fiche');")
    if s.get('onglet'):
        pas.append(f"location.hash = '#' + {J(s['onglet'])}; await attendre(() => document.documentElement.dataset.vue === {J(s['onglet'])}, 'l’onglet'); await pause(1500);")
    if s.get('filtre'):
        pas.append(f"await toucher({J('#segments [data-filtre=' + J(s['filtre']) + ']')}); await pause(3500);")
    if s.get('theme'):
        pas.append(f"await toucher({J('#' + ('themes' if s.get('onglet') == 'agenda' else 'themes-accueil') + ' button[data-theme=' + J(s['theme']) + ']')}); await pause(1200);")
        if s.get('sauf'):
            pas.append(f"await toucher({J('#' + ('themes' if s.get('onglet') == 'agenda' else 'themes-accueil') + ' [data-mode=sauf]')}); await pause(1200);")
    if s.get('jour'):
        pas.append(f"await toucher({J('.jour[data-jour=' + J(s['jour']) + ']')}); await pause(1200);")
    if s.get('une'):
        pas.append(DEVANT % (J(s['une']), J(s['une'])))
    if s.get('haut'):
        pas.append(f"scrollTo({{ top: {int(s['haut'])}, behavior: 'instant' }});")
    return OUTILS + '\n'.join(pas) + "\nawait pause(2500); return 'fait';"


class Iphone:
    def __init__(self, appli):
        self.udid = subprocess.run([os.path.join(ICI, 'iphone.sh')], stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
        self.appli = appli

    def neuve(self):
        simctl('uninstall', self.udid, PAQUET)
        simctl('install', self.udid, self.appli, check=True)

    def ouvrir(self, *arguments, **consignes):
        simctl('terminate', self.udid, PAQUET)
        time.sleep(1)
        r = simctl('launch', self.udid, PAQUET, *arguments, check=True, env={**os.environ, **{'SIMCTL_CHILD_' + k: v for k, v in consignes.items()}})
        self.pid = re.search(r': (\d+)\s*$', r.stdout)[1]

    def attendre(self, motif, secondes=150):
        """La première ligne du journal de l'appli lancée qui contient ce motif."""
        fin = time.monotonic() + secondes
        while time.monotonic() < fin:
            r = simctl('spawn', self.udid, 'log', 'show', '--last', '5m', '--style', 'compact', '--predicate', f'subsystem == "{PAQUET}" AND processID == {self.pid}')
            vues = [x for x in r.stdout.splitlines() if motif in x]
            if vues:
                return vues[0]
            time.sleep(2)
        raise RuntimeError(f'« {motif} » absent du journal au bout de {secondes} s')

    def accueil_neuf(self):
        """L'écran d'accueil relancé, pour que l'icône de Calendrier prenne la date du Mac."""
        simctl('spawn', self.udid, 'launchctl', 'stop', 'com.apple.SpringBoard')
        time.sleep(20)

    def heure(self, quand):
        simctl('status_bar', self.udid, 'override', '--time', datetime.datetime.fromisoformat(quand).strftime('%H:%M') if quand else '9:41')

    def photo(self, chemin):
        simctl('io', self.udid, 'screenshot', chemin, check=True)


def un_ecran(t, s, sortie):
    if not s.get('villes'):
        t.neuve()
    t.heure(s.get('quand'))
    arguments = ['-essai-villes', ':'.join(s['villes'])] if s.get('villes') else []
    if s.get('q'):
        arguments += ['-adresse', s['q']]
    t.ouvrir(*arguments, ESSAI_AVANT=HORLOGE % s['quand'] if s.get('quand') else '', ESSAI_GESTE=gestes(s))
    dit = t.attendre('geste')
    if 'geste : ' not in dit or 'fait' not in dit:
        raise RuntimeError(dit)
    t.photo(os.path.join(sortie, s['nom'] + '.png'))


def le_widget(t, s, sortie, fabrication):
    quand = s['quand']
    jour = widget_du_jour(en_ligne('evenements.json')['evenements'], en_ligne('widget.json')['villes'], quand[:10])
    siennes = set(s['villes'])
    for x in jour['jours'].values():   # celles de la scène seulement : tout tient dans l'environnement de l'appli
        for k in x:
            x[k] = [e for e in x[k] if siennes & set(e['villes'])]
    t.ouvrir('-essai-villes', ':'.join(s['villes']), ESSAI_WIDGET=json.dumps(jour, ensure_ascii=False))
    t.attendre('page :')
    time.sleep(3)
    shutil.rmtree(PHOTOS, ignore_errors=True)
    with a_l_heure(quand):
        t.accueil_neuf()
        t.heure(quand)
        with open(os.path.join(sortie, 'widget.log'), 'w') as journal:
            r = subprocess.run(['xcodebuild', 'test-without-building', '-project', 'OnSort.xcodeproj', '-scheme', 'AuDoigt', '-destination', 'id=' + t.udid, '-derivedDataPath', fabrication,
                                '-only-testing:AuDoigt/AuDoigt/testImage'], stdout=journal, stderr=subprocess.STDOUT)
    for f in sorted(os.listdir(PHOTOS)) if os.path.isdir(PHOTOS) else []:
        if f != '6-widget.png':
            shutil.copy(os.path.join(PHOTOS, f), os.path.join(sortie, 'pose-' + f))
    if r.returncode or not os.path.isfile(os.path.join(PHOTOS, '6-widget.png')):
        raise RuntimeError('le widget ne s’est pas posé (widget.log, pose-*.png)')
    shutil.copy(os.path.join(PHOTOS, '6-widget.png'), os.path.join(sortie, s['nom'] + '.png'))


def main():
    fabrication, sortie, *noms = sys.argv[1:]
    os.makedirs(sortie, exist_ok=True)
    with open(os.path.join(ICI, 'scenes.json'), encoding='utf-8') as f:
        scenes = [s for s in json.load(f) if not noms or s['nom'] in noms]
    t = Iphone(os.path.join(fabrication, 'Build', 'Products', 'Debug-iphonesimulator', 'OnSort.app'))
    t.neuve()
    # l'iPhone simulé vient de démarrer et finit de s'installer : la première page y prend plusieurs minutes, les suivantes quelques secondes
    t.ouvrir()
    t.attendre('page :', 900)
    ratees = []
    # le widget en dernier : poser le sien change l'écran d'accueil, et l'horloge
    for s in sorted(scenes, key=lambda s: s.get('onglet') == 'widget'):
        for essai in (1, 2):
            try:
                le_widget(t, s, sortie, fabrication) if s.get('onglet') == 'widget' else un_ecran(t, s, sortie)
                print('ok', s['nom'], flush=True)
                break
            except Exception as x:  # une scène ratée n'emporte pas les autres
                print(f"::{'warning' if essai == 1 else 'error'}::{s['nom']} : {type(x).__name__} {str(x)[:400]}", flush=True)
        else:
            ratees.append(s['nom'])
    sys.exit(1 if ratees else 0)


if __name__ == '__main__':
    main()
