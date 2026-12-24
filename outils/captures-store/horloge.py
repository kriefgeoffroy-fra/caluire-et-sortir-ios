#!/usr/bin/env python3
"""L'horloge du Mac pendant les captures de l'App Store (lancer.sh) : « garder FICHIER » note l'heure vraie avant de la
changer, « rendre FICHIER » la remet, le temps passé compris. Sur une machine de GitHub, pas sur un Mac à soi."""
import json
import subprocess
import sys
import time

ordre, fichier = sys.argv[1:3]
if ordre == 'garder':
    subprocess.run(['sudo', 'systemsetup', '-setusingnetworktime', 'off'], capture_output=True)
    subprocess.run(['sudo', 'launchctl', 'bootout', 'system/com.apple.timed'], capture_output=True)
    with open(fichier, 'w') as f:
        json.dump({'vraie': time.time(), 'marche': time.monotonic()}, f)
else:
    with open(fichier) as f:
        note = json.load(f)
    vraie = note['vraie'] + time.monotonic() - note['marche']
    subprocess.run(['sudo', 'date', '-u', time.strftime('%m%d%H%M%Y.%S', time.gmtime(vraie))], check=True, stdout=subprocess.DEVNULL)
    print('Heure rendue au Mac :', time.strftime('%d/%m/%Y %H:%M:%S'))
