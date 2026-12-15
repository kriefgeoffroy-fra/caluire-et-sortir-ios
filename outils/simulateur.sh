#!/usr/bin/env bash
# Essai de l'appli dans le simulateur d'un iPhone 6,9 pouces (la taille des captures de l'App Store) :
# installation, une capture par onglet, l'ajout d'un rendez-vous à Calendrier, la feuille de partage, la demande d'un
# jeton à Apple, le mode sombre, puis le journal de l'appli (ce que la page voit du pont).
# Chaque écran est une ouverture de l'appli avec ses arguments d'essai (-adresse, -essai), compris par les versions
# d'essai seulement : une adresse caluireetsortir:// lancée de l'extérieur ferait apparaître une confirmation d'iOS.
# Usage : outils/simulateur.sh <dossier de l'appli .app> <dossier des captures>
set -euo pipefail
APPLI="$1"
SORTIE="$2"
PAQUET=fr.caluireetsortir.app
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

ouvrir() { # arguments de l'appli
  xcrun simctl terminate "$UDID" "$PAQUET" 2>/dev/null || true
  sleep 1
  xcrun simctl launch "$UDID" "$PAQUET" "$@"
}
capture() { xcrun simctl io "$UDID" screenshot "$SORTIE/$1.png"; }

ouvrir
sleep 25
capture 1-accueil

n=2
for onglet in agenda resultats lieux rappels; do
  ouvrir -adresse "/?onglet=$onglet"
  sleep 14
  capture "$n-$onglet"
  n=$((n + 1))
done

# un rendez-vous de l'agenda, ouvert dans la fiche d'ajout de Calendrier
ID=$(curl -sSf --max-time 20 https://caluire-et-sortir.fr/evenements.json | python3 -c '
import json, sys
try:
    liste = json.load(sys.stdin).get("evenements") or []
except Exception:
    liste = []
ids = [str(e["id"]) for e in liste if isinstance(e, dict) and e.get("id") and e.get("debut") and e.get("titre")]
print(ids[0] if ids else "")') || ID=""
if [ -n "$ID" ]; then
  ouvrir -essai "agenda:$ID"
  sleep 20
  capture "$n-ajout-agenda"
else
  echo "evenements.json illisible depuis la machine d'essai : pas d'essai de l'ajout à Calendrier"
fi
n=$((n + 1))

ouvrir -essai partage
sleep 20
capture "$n-partage"
n=$((n + 1))

# un jeton d'Apple (le simulateur n'en obtient pas toujours : le journal le dit)
ouvrir -essai jeton
sleep 15

xcrun simctl ui "$UDID" appearance dark || true
ouvrir
sleep 20
capture "$n-accueil-sombre"

xcrun simctl spawn "$UDID" log show --last 20m --style compact \
  --predicate 'subsystem == "fr.caluireetsortir.app"' > "$SORTIE/journal.txt" || true
echo "--- journal de l'appli ---"
cat "$SORTIE/journal.txt"
