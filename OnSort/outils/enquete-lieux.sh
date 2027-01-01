#!/usr/bin/env bash
# Provisoire : dans l'onglet Lieux, l'icône d'une ville manque à l'écran de l'iPhone. Le même écran, un style coupé à la fois.
set -euo pipefail
SORTIE="$2"; PAQUET=fr.onsorta.app
mkdir -p "$SORTIE"
UDID=$("$(dirname "$0")/iphone.sh")
xcrun simctl uninstall "$UDID" "$PAQUET" 2>/dev/null || true
xcrun simctl install "$UDID" "$1"
GESTE="await new Promise(f => setTimeout(f, 2500)); return JSON.stringify([document.getAnimations().length, ...[...document.querySelectorAll('#villes .ville')].map(b => { const i = b.firstElementChild, r = i.getBoundingClientRect(), s = getComputedStyle(i), q = getComputedStyle(b); return [b.dataset.ville.slice(0, 6), Math.round(r.x), Math.round(r.y), Math.round(r.width), s.opacity, s.filter, s.transform, q.transform]; })]);"
prendre() { # nom, style, onglet, attentes de plus
  local nom="$1" css="$2" onglet="$3" pid fin
  xcrun simctl terminate "$UDID" "$PAQUET" 2>/dev/null || true
  sleep 1
  pid=$(SIMCTL_CHILD_ESSAI_AVANT="const f = new CSSStyleSheet(); f.replaceSync('$css'); document.adoptedStyleSheets = [...document.adoptedStyleSheets, f];" SIMCTL_CHILD_ESSAI_GESTE="$GESTE" \
    xcrun simctl launch "$UDID" "$PAQUET" -essai-villes ecully:rillieux-la-pape:sathonay-camp -adresse "?onglet=$onglet" | sed -nE 's/.*: ([0-9]+)$/\1/p' | tail -1)
  fin=$((SECONDS + 120))
  until xcrun simctl spawn "$UDID" log show --last 5m --style compact --predicate "subsystem == \"$PAQUET\" AND processID == $pid" 2>/dev/null | grep -F 'geste' || [ "$SECONDS" -ge "$fin" ]; do sleep 2; done
  xcrun simctl io "$UDID" screenshot "$SORTIE/enquete-$nom.png"
  shift 3
  for s in "$@"; do sleep "$s"; xcrun simctl io "$UDID" screenshot "$SORTIE/enquete-$nom-plus$s.png"; done
}
prendre 0-tel-quel ':root{--rien:0}' lieux 6 14
prendre 1-sans-filtre '.ville.pale .ville-ic{filter:none!important}' lieux
prendre 2-sans-ombre '.ville-ic svg{filter:none!important}' lieux
prendre 3-sans-reduction '.ville.pale .ville-ic{transform:none!important}' lieux
prendre 4-sans-passage '.ville{view-transition-name:none!important}' lieux
prendre 5-sans-transition '.ville-ic{transition:none!important}' lieux
prendre 6-sans-opacite '.ville.pale .ville-ic{opacity:1!important}' lieux
prendre 7-rien '.ville.pale .ville-ic{opacity:.42!important;filter:none!important;transform:none!important}.ville-ic svg{filter:none!important}' lieux
