#!/usr/bin/env bash
# « On sort » essayée au doigt dans l'iPhone simulé (AuDoigt.swift, à côté) : l'appli tout juste installée, les villes choisies au toucher, puis le
# widget posé sur l'écran d'accueil, ce qu'il montre, et un de ses rendez-vous touché.
# Usage : outils/au-doigt/lancer.sh <dossier de fabrication> <dossier des captures>, depuis le dossier du projet, après
#   xcodegen generate --spec au-doigt.yml et xcodebuild build-for-testing -scheme AuDoigt
set -euo pipefail
FABRICATION="$1"
SORTIE="$2"
ICI=$(cd "$(dirname "$0")" && pwd)
PAQUET=fr.onsorta.app
PHOTOS=/tmp/on-sort-au-doigt
mkdir -p "$SORTIE"
rm -rf "$PHOTOS"
UDID=$("$ICI/../iphone.sh")
neuve() { xcrun simctl uninstall "$UDID" "$PAQUET" 2>/dev/null || true; xcrun simctl install "$UDID" "$FABRICATION/Build/Products/Debug-iphonesimulator/OnSort.app"; }
# une ouverture pour rien : un iPhone simulé qui vient de démarrer met plusieurs minutes à montrer sa première page, plus que l'essai n'attend
neuve
xcrun simctl launch "$UDID" "$PAQUET" > /dev/null
fin=$((SECONDS + 900))
until xcrun simctl spawn "$UDID" log show --last 5m --style compact --predicate "subsystem == \"$PAQUET\"" 2>/dev/null | grep -qF "page :" || [ "$SECONDS" -ge "$fin" ]; do sleep 5; done
# tout juste installée : ni villes, ni rien d'un essai d'avant
neuve
code=0
xcodebuild test-without-building -project OnSort.xcodeproj -scheme AuDoigt -destination "id=$UDID" -derivedDataPath "$FABRICATION" \
  -only-testing:AuDoigt/AuDoigt/testVilles -only-testing:AuDoigt/AuDoigt/testWidget \
  > "$SORTIE/au-doigt.log" 2>&1 || code=$?
for f in "$PHOTOS"/*; do [ -e "$f" ] && cp "$f" "$SORTIE/doigt-$(basename "$f")"; done
xcrun simctl spawn "$UDID" log show --last 20m --style compact --predicate "subsystem == \"$PAQUET\"" > "$SORTIE/doigt-journal.txt" 2>/dev/null || true
echo "--- ce que dit le widget posé"
cat "$SORTIE/doigt-widget-lignes.txt" 2>/dev/null || echo "(rien)"
echo
echo "--- l'essai au doigt"
grep -E 'error:|Test Case .*(passed|failed)|\*\* TEST' "$SORTIE/au-doigt.log" | sort -u | head -40 || true
if [ "$code" -ne 0 ]; then echo "::error::L'essai au doigt ne passe pas (voir plus haut)."; fi
exit "$code"
