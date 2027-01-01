#!/usr/bin/env bash
# Provisoire : dans la barre des villes, deux filtres l'un dans l'autre déplacent les icônes pâles sur iPhone. Le même écran avec un seul filtre.
set -euo pipefail
SORTIE="$2"; PAQUET=fr.onsorta.app
mkdir -p "$SORTIE"
UDID=$("$(dirname "$0")/iphone.sh")
xcrun simctl uninstall "$UDID" "$PAQUET" 2>/dev/null || true
xcrun simctl install "$UDID" "$1"
prendre() { # nom, style, adresse, geste
  local pid fin
  xcrun simctl terminate "$UDID" "$PAQUET" 2>/dev/null || true
  sleep 1
  pid=$(SIMCTL_CHILD_ESSAI_AVANT="const f = new CSSStyleSheet(); f.replaceSync('$2'); document.adoptedStyleSheets = [...document.adoptedStyleSheets, f];" \
    SIMCTL_CHILD_ESSAI_GESTE="const pause = ms => new Promise(f => setTimeout(f, ms)); await pause(2500); $4 await pause(2500); return JSON.stringify([...document.querySelectorAll('#villes .ville')].map(b => { const i = b.firstElementChild, r = i.getBoundingClientRect(); return [b.dataset.ville.slice(0, 6), Math.round(r.x), Math.round(r.y), Math.round(r.width), getComputedStyle(i).filter, getComputedStyle(i.firstElementChild).filter]; }));" \
    xcrun simctl launch "$UDID" "$PAQUET" -essai-villes ecully:rillieux-la-pape:sathonay-camp -adresse "$3" | sed -nE 's/.*: ([0-9]+)$/\1/p' | tail -1)
  fin=$((SECONDS + 600))
  until xcrun simctl spawn "$UDID" log show --last 5m --style compact --predicate "subsystem == \"$PAQUET\" AND processID == $pid" 2>/dev/null | grep -F 'geste' || [ "$SECONDS" -ge "$fin" ]; do sleep 2; done
  xcrun simctl io "$UDID" screenshot "$SORTIE/enquete-$1.png"
}
UN='.ville.pale .ville-ic{filter:none!important}.ville-ic svg{filter:saturate(1) drop-shadow(0 6px 9px rgb(11 13 20 / .22))!important;transition:filter .3s}.ville.pale .ville-ic svg{filter:saturate(.55) drop-shadow(0 6px 9px rgb(11 13 20 / .22))!important}'
SEULE="document.querySelector('#villes [data-ville=\"rillieux-la-pape\"]').click();"
prendre 1-lieux-un-filtre "$UN" '?onglet=lieux' ''
prendre 2-accueil-seule-tel-quel ':root{--rien:0}' '?onglet=accueil' "$SEULE"
prendre 3-accueil-seule-un-filtre "$UN" '?onglet=accueil' "$SEULE"
