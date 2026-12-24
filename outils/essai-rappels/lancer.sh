#!/usr/bin/env bash
# Essai des rappels sur de vraies notifications, dans un iPhone simulé (macOS, Xcode) : la notification arrive, on reste
# appuyé dessus, on touche « Itinéraire » ou « Agenda », et la carte ou la fiche de Calendrier s'ouvre.
#   - le simulateur reçoit la notification telle que le serveur du site l'écrit (mac.py) ;
#   - il voit le site servi par ce Mac (serveur.py) : le pare-feu du vrai site coupe flux.php aux machines de GitHub, et
#     l'ajout à Calendrier ne s'y essayait pas.
# Change /etc/hosts : sur une machine de GitHub, pas sur un Mac à soi.
# Usage : outils/essai-rappels/lancer.sh <dossier de fabrication> <dossier des captures>, après
#   xcodegen generate --spec essai-rappels.yml et xcodebuild build-for-testing -scheme EssaiRappels
set -euo pipefail
FABRICATION="$1"
SORTIE="$2"
ICI=$(cd "$(dirname "$0")" && pwd)
HOTE=caluire-et-sortir.fr
PAQUET=fr.caluireetsortir.app
ORDRES=/tmp/essai-rappels
TRAVAIL=$(mktemp -d)
mkdir -p "$SORTIE"
rm -rf "$ORDRES"
mkdir -p "$ORDRES"

# ----- le site sur ce Mac
ADRESSE=$(python3 -c "import socket; print(socket.gethostbyname('$HOTE'))")
curl -sSf --max-time 30 -o "$TRAVAIL/evenements.json" "https://$HOTE/evenements.json"
"$ICI/certificat.sh" "$TRAVAIL"
echo "127.0.0.1 $HOTE" | sudo tee -a /etc/hosts > /dev/null
sudo dscacheutil -flushcache || true
sudo killall -HUP mDNSResponder || true
sudo "$(command -v python3)" "$ICI/serveur.py" "$ADRESSE" "$TRAVAIL" > "$SORTIE/serveur.log" 2>&1 &
pret=0
for _ in $(seq 1 30); do
  if curl -sSf --max-time 20 --cacert "$TRAVAIL/ca.pem" -o /dev/null "https://$HOTE/manifest.webmanifest"; then pret=1; break; fi
  sleep 1
done
if [ "$pret" = 0 ]; then echo "::error::Le site servi par ce Mac ne répond pas."; cat "$SORTIE/serveur.log"; exit 1; fi

# ----- l'iPhone : le plus grand « Pro Max » du dernier iOS installé, en français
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
if [ -z "$UDID" ]; then echo "::error::Aucun iPhone Pro Max dans les simulateurs installés."; exit 1; fi
prefs="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Preferences/.GlobalPreferences.plist"
xcrun simctl shutdown "$UDID" 2>/dev/null || true
mkdir -p "$(dirname "$prefs")"
[ -f "$prefs" ] || printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
  '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
  '<plist version="1.0"><dict/></plist>' > "$prefs"
for cle in AppleLanguages AppleLocale; do plutil -remove "$cle" "$prefs" 2>/dev/null || true; done
plutil -insert AppleLanguages -json '["fr-FR"]' "$prefs"
plutil -insert AppleLocale -string fr_FR "$prefs"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b > /dev/null
xcrun simctl keychain "$UDID" add-root-cert "$TRAVAIL/ca.pem"
xcrun simctl install "$UDID" "$FABRICATION/Build/Products/Debug-iphonesimulator/CaluireEtSortir.app"
echo "Simulateur : $(xcrun simctl list devices | grep "$UDID" | head -1)"

# ----- le journal de l'appli, puis l'essai
xcrun simctl spawn "$UDID" log stream --level default --style compact \
  --predicate "subsystem == \"$PAQUET\"" > "$SORTIE/journal.txt" 2>&1 &
# Un premier lancement hors de l'essai : un iPhone simulé tout neuf prépare son système et met parfois plus de deux
# minutes à montrer sa première page (iOS 27.2, le 24/12/2026).
debut=$SECONDS
xcrun simctl launch "$UDID" "$PAQUET" > /dev/null
until grep -qF 'page :' "$SORTIE/journal.txt" || [ $((SECONDS - debut)) -ge 420 ]; do sleep 3; done
if grep -qF 'page :' "$SORTIE/journal.txt"; then
  echo "Première page affichée en $((SECONDS - debut)) s"
else
  echo "::warning::Première page toujours pas affichée au bout de $((SECONDS - debut)) s"
fi
xcrun simctl terminate "$UDID" "$PAQUET" || true
python3 "$ICI/mac.py" "$UDID" "$ORDRES" "$SORTIE" "$SORTIE/journal.txt" "$TRAVAIL/evenements.json" > "$SORTIE/mac.log" 2>&1 &
MAC=$!
sleep 2
code=0
xcodebuild test-without-building -project CaluireEtSortir.xcodeproj -scheme EssaiRappels -destination "id=$UDID" \
  -derivedDataPath "$FABRICATION" -resultBundlePath "$TRAVAIL/resultat.xcresult" > "$SORTIE/essai.log" 2>&1 || code=$?
kill "$MAC" 2>/dev/null || true
cp "$ORDRES"/arbre-*.txt "$SORTIE/" 2>/dev/null || true
echo "--- demandes de l'essai"
cat "$SORTIE/mac.log"
echo "--- échecs"
grep -E 'error:|Test Case .*(passed|failed)|\*\* TEST' "$SORTIE/essai.log" | sort -u | head -60 || true
if [ "$code" -ne 0 ]; then echo "::error::L'essai des rappels a échoué (voir plus haut)."; fi
exit "$code"
