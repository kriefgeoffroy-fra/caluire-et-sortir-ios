#!/usr/bin/env bash
# L'iPhone simulé des essais et des images : le plus grand « Pro Max » du dernier iOS installé (6,9 pouces, la taille des captures de l'App Store),
# en français, en clair, à la taille de texte d'origine, avec une barre d'état propre. Démarré, son identifiant sur la sortie ; le reste au journal.
# Commun à simulateur.sh, à au-doigt/lancer.sh et à captures.py.
# Usage : UDID=$(outils/iphone.sh)
set -euo pipefail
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
  echo "::error::Aucun iPhone Pro Max dans les simulateurs installés." >&2
  xcrun simctl list devices available >&2
  exit 1
fi

# en français (feuille de partage, fiche de Calendrier, dates), réglé avant son démarrage
prefs="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Preferences/.GlobalPreferences.plist"
xcrun simctl shutdown "$UDID" 2>/dev/null || true
mkdir -p "$(dirname "$prefs")"
[ -f "$prefs" ] || printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
  '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
  '<plist version="1.0"><dict/></plist>' > "$prefs"
for cle in AppleLanguages AppleLocale; do plutil -remove "$cle" "$prefs" > /dev/null 2>&1 || true; done
plutil -insert AppleLanguages -json '["fr-FR"]' "$prefs" >&2
plutil -insert AppleLocale -string fr_FR "$prefs" >&2

xcrun simctl boot "$UDID" >&2
xcrun simctl bootstatus "$UDID" -b >&2
xcrun simctl ui "$UDID" appearance light >&2 || true
xcrun simctl ui "$UDID" content_size large >&2 || true
xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100 >&2 || true
echo "Simulateur : $(xcrun simctl list devices | grep "$UDID" | head -1)" >&2
echo "$UDID"
