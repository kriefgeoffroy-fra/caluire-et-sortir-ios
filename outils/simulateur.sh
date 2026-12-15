#!/usr/bin/env bash
# Essai de l'appli dans le simulateur d'un iPhone 6,9 pouces (la taille des captures de l'App Store) :
# installation, ouverture, une capture par onglet, puis le journal de l'appli (ce que la page voit du pont).
# Usage : outils/simulateur.sh <dossier de l'appli .app> <dossier des captures>
set -euo pipefail
APPLI="$1"
SORTIE="$2"
mkdir -p "$SORTIE"

# le plus grand iPhone « Pro Max » du dernier iOS installé
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
appareils = json.load(sys.stdin)["devices"]
def version(nom):
    m = re.search(r"iOS-(\d+)-(\d+)", nom)
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)
choix = None
for systeme in sorted(appareils, key=version):
    for a in appareils[systeme]:
        if "iOS" in systeme and "Pro Max" in a["name"]:
            choix = a["udid"]
print(choix or "")')
if [ -z "$UDID" ]; then
  echo "::error::Aucun iPhone Pro Max dans les simulateurs installés."
  xcrun simctl list devices available
  exit 1
fi
echo "Simulateur : $(xcrun simctl list devices | grep "$UDID" | head -1)"

xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
# barre d'état propre pour les captures de l'App Store
xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
xcrun simctl install "$UDID" "$APPLI"
xcrun simctl launch "$UDID" fr.caluireetsortir.app
sleep 25
xcrun simctl io "$UDID" screenshot "$SORTIE/1-accueil.png"

n=2
for onglet in agenda resultats lieux rappels; do
  xcrun simctl openurl "$UDID" "caluireetsortir://ouvrir?chemin=%2F%3Fonglet%3D$onglet"
  sleep 10
  xcrun simctl io "$UDID" screenshot "$SORTIE/$n-$onglet.png"
  n=$((n + 1))
done

# mode sombre : l'accueil
xcrun simctl ui "$UDID" appearance dark || true
xcrun simctl openurl "$UDID" "caluireetsortir://ouvrir?chemin=%2F"
sleep 10
xcrun simctl io "$UDID" screenshot "$SORTIE/$n-accueil-sombre.png"

xcrun simctl spawn "$UDID" log show --last 10m --style compact \
  --predicate 'subsystem == "fr.caluireetsortir.app"' > "$SORTIE/journal.txt" || true
echo "--- journal de l'appli ---"
cat "$SORTIE/journal.txt"
