#!/usr/bin/env bash
# Les écrans de l'appli pour les captures de l'App Store, dans un iPhone 6,9 pouces simulé (macOS, Xcode), l'iPhone mis au
# jour choisi : l'agenda en ligne connaît déjà les rendez-vous des semaines qui viennent, et ces écrans montrent ce que
# l'appli affichera ce jour-là. Rien d'inventé ; seules les mentions de la bêta sont retirées, comme à la sortie.
#   - le Mac sert le site au simulateur (outils/essai-rappels/serveur.py) et envoie le rappel (mac.py) ;
#   - un essai d'Apple pilote l'iPhone (CapturesStore.swift) : le widget se pose et l'écran se verrouille comme avec un doigt.
# Change /etc/hosts et l'horloge : sur une machine de GitHub, pas sur un Mac à soi.
# Réglages (environnement) : JOUR (AAAA-MM-JJ), FICHE (le rendez-vous de la fiche et du rappel, le lendemain de JOUR),
#   CLOCHES (identifiants des rappels posés, séparés par des virgules), CONCERT (les spectacles des fiches
#   3-fiche-concert, 3-fiche-concert-2... ; en prendre dont l'appli affiche déjà la photo : « visuel » dans evenements.json).
# Usage : outils/captures-store/lancer.sh <dossier de fabrication> <dossier des captures>, après
#   xcodegen generate --spec captures-store.yml et xcodebuild build-for-testing -scheme CapturesStore
set -euo pipefail
FABRICATION="$1"
SORTIE="$2"
ICI=$(cd "$(dirname "$0")" && pwd)
RAPPELS_ICI="$ICI/../essai-rappels"
HOTE=caluire-et-sortir.fr
PAQUET=fr.caluireetsortir.app
ORDRES=/tmp/essai-rappels
# pas dans le dossier provisoire du Mac : quand l'horloge avance de quinze jours, macOS le vide
TRAVAIL=$(mktemp -d "${RUNNER_TEMP:-/tmp}/captures-store.XXXXXX")
: "${JOUR:?AAAA-MM-JJ}" "${FICHE:?identifiant}" "${CLOCHES:=$FICHE}" "${CONCERT:=$FICHE}"
mkdir -p "$SORTIE"
rm -rf "$ORDRES"
mkdir -p "$ORDRES"

# ----- le site sur ce Mac, la page sans la bêta, le widget de ce jour-là
ADRESSE=$(python3 -c "import socket; print(socket.gethostbyname('$HOTE'))")
curl -sSf --max-time 30 -o "$TRAVAIL/evenements.json" "https://$HOTE/evenements.json"
"$RAPPELS_ICI/certificat.sh" "$TRAVAIL"
echo "127.0.0.1 $HOTE" | sudo tee -a /etc/hosts > /dev/null
sudo dscacheutil -flushcache || true
sudo killall -HUP mDNSResponder || true
sudo env SANS_BETA=1 JOUR="$JOUR" RAPPELS="$CLOCHES" "$(command -v python3)" "$RAPPELS_ICI/serveur.py" "$ADRESSE" "$TRAVAIL" \
  > "$SORTIE/serveur.log" 2>&1 &
pret=0
for _ in $(seq 1 30); do
  if curl -sSf --max-time 20 --cacert "$TRAVAIL/ca.pem" -o /dev/null "https://$HOTE/manifest.webmanifest"; then pret=1; break; fi
  sleep 1
done
if [ "$pret" = 0 ]; then echo "::error::Le site servi par ce Mac ne répond pas."; cat "$SORTIE/serveur.log"; exit 1; fi

# ----- ce que l'essai doit savoir : l'horloge du Mac (MMJJhhmmAAAA, la forme de « date »), puis la barre d'état
python3 - "$JOUR" "$FICHE" "$CLOCHES" "$CONCERT" > "$ORDRES/reglages.json" <<'FIN'
import datetime, json, sys, zoneinfo
jour = datetime.date.fromisoformat(sys.argv[1])
matin = datetime.datetime(jour.year, jour.month, jour.day, 9, 41, tzinfo=zoneinfo.ZoneInfo('Europe/Paris'))
# le soir, la barre d'état suit le Mac (« - ») : l'écran verrouillé montre alors le bon jour
print(json.dumps({'matin': matin.strftime('%m%d%H%M%Y ') + matin.isoformat(timespec='milliseconds'), 'soir': jour.strftime('%m%d1800%Y -'),
                  'fiche': sys.argv[2], 'cloches': sys.argv[3], 'concert': sys.argv[4]}))
FIN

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

# ----- le journal de l'appli, un premier lancement (un iPhone simulé tout neuf est lent), puis les captures
xcrun simctl spawn "$UDID" log stream --level default --style compact \
  --predicate "subsystem == \"$PAQUET\"" > "$SORTIE/journal.txt" 2>&1 &
debut=$SECONDS
xcrun simctl launch "$UDID" "$PAQUET" > /dev/null
until grep -qF 'page :' "$SORTIE/journal.txt" || [ $((SECONDS - debut)) -ge 420 ]; do sleep 3; done
echo "Première page : $((SECONDS - debut)) s"
xcrun simctl terminate "$UDID" "$PAQUET" || true
RDV="$FICHE" python3 "$RAPPELS_ICI/mac.py" "$UDID" "$ORDRES" "$SORTIE" "$SORTIE/journal.txt" "$TRAVAIL/evenements.json" > "$SORTIE/mac.log" 2>&1 &
MAC=$!
sleep 2
python3 "$ICI/horloge.py" garder "$TRAVAIL/heure.json"
code=0
xcodebuild test-without-building -project CaluireEtSortir.xcodeproj -scheme CapturesStore -destination "id=$UDID" \
  -derivedDataPath "$FABRICATION" -resultBundlePath "$TRAVAIL/resultat.xcresult" > "$SORTIE/essai.log" 2>&1 || code=$?
python3 "$ICI/horloge.py" rendre "$TRAVAIL/heure.json"
kill "$MAC" 2>/dev/null || true
cp "$ORDRES"/arbre-*.txt "$SORTIE/" 2>/dev/null || true
echo "--- demandes"
cat "$SORTIE/mac.log"
echo "--- échecs"
grep -E 'error:|Test Case .*(passed|failed)|\*\* TEST' "$SORTIE/essai.log" | sort -u | head -60 || true
if [ "$code" -ne 0 ]; then echo "::error::Des captures manquent (voir plus haut)."; fi
exit "$code"
