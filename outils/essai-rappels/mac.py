#!/usr/bin/env python3
"""Le côté Mac de l'essai des rappels : ce que l'essai (EssaiRappels.swift) ne peut pas faire depuis le simulateur.

Il lit les demandes que l'essai pose dans ORDRES (un fichier .ordre chacune), les fait, et répond « oui » ou « non » dans
un fichier .fait :
  - rappel CAS : envoie une notification telle que le serveur du site l'écrit (lib/apns.php : catégorie, url, agenda,
    itineraire). CAS : veille (la journée dans l'agenda), jour (la fiche du rendez-vous), sanslieu (sans itinéraire) ;
  - repere : le journal de l'appli se relit à partir de maintenant ;
  - attendre SECONDES TEXTE : ce texte arrive-t-il au journal de l'appli depuis le repère ?
  - ouvrir [ARGUMENTS], fermer : l'appli (« fermer » aussi pour Safari). Par simctl : un Mac lent dépasse le délai de
    l'outil d'essai d'Apple pour lancer une appli ;
  - capture NOM ;
  - moteur : ferme le moteur des pages, comme iOS le fait quand la mémoire manque ;
  - etat HH:MM : une barre d'état propre, à cette heure (captures de l'App Store) ;
  - horloge MMJJhhmmAAAA HH:MM : la même, et ce jour et cette heure à l'horloge du Mac, que l'iPhone simulé suit (captures
    de l'App Store seulement ; outils/captures-store/lancer.sh rend la vraie heure à la fin).
RDV=identifiant dans l'environnement : ce rendez-vous-là plutôt que le prochain de l'agenda.
Usage : mac.py UDID ORDRES SORTIE JOURNAL EVENEMENTS
"""
import datetime
import json
import os
import pathlib
import subprocess
import sys
import time
import urllib.parse

UDID, ORDRES, SORTIE, JOURNAL, EVENEMENTS = sys.argv[1:6]
PAQUET = 'fr.caluireetsortir.app'
ordres, sortie, journal = pathlib.Path(ORDRES), pathlib.Path(SORTIE), pathlib.Path(JOURNAL)
repere = 0
envois = 0


def rendez_vous():
    """Un vrai rendez-vous à venir de l'agenda en ligne : à heure fixe, avec un lieu et un texte."""
    with open(EVENEMENTS, encoding='utf-8') as f:
        liste = json.load(f)['evenements']
    if os.environ.get('RDV'):
        return next(e for e in liste if e['id'] == os.environ['RDV'])
    demain = (datetime.datetime.now() + datetime.timedelta(hours=12)).strftime('%Y-%m-%dT%H:%M')
    bons = [e for e in liste if len(e.get('debut') or '') >= 16 and e['debut'] > demain and e.get('lieu') and e.get('resume')
            and not e.get('annule') and not e.get('retire') and not e.get('journee')]
    return min(bons, key=lambda e: e['debut'])


RDV = rendez_vous()
print(f"Rendez-vous de l'essai : {RDV['id']}, {RDV['titre']}, {RDV['debut']}, {RDV['lieu']}", flush=True)


def rappel(cas):
    global envois
    envois += 1
    jour, ident = RDV['debut'][:10], RDV['id']
    heure = RDV['debut'][11:16].replace(':', 'h').lstrip('0')
    titre = 'Demain à Caluire' if cas == 'veille' else 'Ce soir à Caluire'
    lieu = '' if cas == 'sanslieu' else ' (' + RDV['lieu'].split(',')[0] + ')'
    charge = {'aps': {'alert': {'title': titre, 'body': f"{heure} : {RDV['titre']}{lieu}"[:220]}, 'sound': 'default',
                      'thread-id': f'essai-{envois}', 'category': 'rdv-agenda' if cas == 'sanslieu' else 'rdv'},
              'url': f'./?jour={jour}' if cas == 'veille' else f'./?e={ident}', 'agenda': f'flux.php?id={ident}'}
    if cas != 'sanslieu':
        charge['itineraire'] = 'https://www.google.com/maps/search/?api=1&query=' + urllib.parse.quote(RDV['lieu'], safe='')
    fichier = sortie / 'rappel.json'
    fichier.write_text(json.dumps(charge, ensure_ascii=False), encoding='utf-8')
    # une fois, simctl est resté bloqué près de dix minutes (le 24/12/2026) : on coupe et on renvoie
    for _ in range(2):
        try:
            return subprocess.run(['xcrun', 'simctl', 'push', UDID, PAQUET, str(fichier)], timeout=35).returncode == 0
        except subprocess.TimeoutExpired:
            print('simctl push bloqué, coupé au bout de 35 s', flush=True)
    return False


def lu():
    if not journal.exists():
        return ''
    with open(journal, 'rb') as f:
        f.seek(repere)
        return f.read().decode('utf-8', 'replace')


def faire(ordre):
    global repere
    mot, _, reste = ordre.partition(' ')
    if mot == 'rappel':
        return rappel(reste)
    if mot == 'repere':
        repere = journal.stat().st_size if journal.exists() else 0
        return True
    if mot == 'attendre':
        secondes, _, texte = reste.partition(' ')
        fin = time.time() + float(secondes)
        while time.time() < fin:
            if texte in lu():
                return True
            time.sleep(0.4)
        return texte in lu()
    if mot == 'ouvrir':
        return subprocess.run(['xcrun', 'simctl', 'launch', UDID, PAQUET, *reste.split()]).returncode == 0
    if mot == 'fermer':
        for paquet in ('com.apple.mobilesafari', PAQUET):
            subprocess.run(['xcrun', 'simctl', 'terminate', UDID, paquet], capture_output=True)
        return True
    if mot == 'capture':
        return subprocess.run(['xcrun', 'simctl', 'io', UDID, 'screenshot', str(sortie / (reste + '.png'))],
                              capture_output=True).returncode == 0
    if mot == 'etat':
        return subprocess.run(['xcrun', 'simctl', 'status_bar', UDID, 'override', '--time', reste, '--dataNetwork', 'wifi',
                               '--wifiMode', 'active', '--wifiBars', '3', '--cellularMode', 'active', '--cellularBars', '4',
                               '--batteryState', 'charged', '--batteryLevel', '100'], capture_output=True).returncode == 0
    if mot == 'horloge':
        jour, _, heure = reste.partition(' ')
        return faire('etat ' + heure) and subprocess.run(['sudo', '-n', 'date', jour], capture_output=True).returncode == 0
    if mot == 'moteur':
        return subprocess.run(['pkill', '-9', '-f', 'com.apple.WebKit.WebContent']).returncode == 0
    return False


while True:
    for demande in sorted(ordres.glob('*.ordre'), key=os.path.getmtime):
        texte = demande.read_text(encoding='utf-8').strip()
        demande.unlink()
        depart = time.time()
        reponse = 'oui' if faire(texte) else 'non'
        print(f'{time.strftime("%H:%M:%S")} {texte} : {reponse} ({time.time() - depart:.1f} s)', flush=True)
        provisoire = demande.with_suffix('.provisoire')
        provisoire.write_text(reponse, encoding='utf-8')
        provisoire.rename(demande.with_suffix('.fait'))
    time.sleep(0.1)
