#!/usr/bin/env bash
# Essai de l'appli dans le simulateur d'un iPhone 6,9 pouces (la taille des captures de l'App Store) :
# installation, une capture par onglet, l'ajout d'un rendez-vous à Calendrier, les boutons d'un rappel (« Agenda » et
# « Itinéraire »), la feuille de partage, la demande d'un jeton à Apple, les aperçus du widget de l'écran d'accueil, la
# taille du texte de l'iPhone passée à la page, le mode sombre, puis le journal de l'appli (ce que la page voit du pont).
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

# l'iPhone en français (feuille de partage, fiche de Calendrier, dates), réglé avant son démarrage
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
xcrun simctl bootstatus "$UDID" -b
# barre d'état propre pour les captures de l'App Store
xcrun simctl status_bar "$UDID" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
xcrun simctl install "$UDID" "$APPLI"

PID=0
ouvrir() { # arguments de l'appli ; PID : le processus lancé
  local sortie
  xcrun simctl terminate "$UDID" "$PAQUET" 2>/dev/null || true
  sleep 1
  sortie=$(xcrun simctl launch "$UDID" "$PAQUET" "$@")
  echo "$sortie"
  PID=$(printf '%s\n' "$sortie" | sed -nE 's/.*: ([0-9]+)$/\1/p' | tail -1)
  PID=${PID:-0}
}
# attend qu'une ligne du journal de l'appli lancée contienne le motif (au plus $2 secondes), puis laisse $3 secondes
# à l'affichage : un Mac lent met plus de 30 secondes à charger la page, une pause fixe capturait un écran vide
attendre() {
  local motif="$1" fin=$((SECONDS + ${2:-120}))
  while [ "$SECONDS" -lt "$fin" ]; do
    if xcrun simctl spawn "$UDID" log show --last 5m --style compact \
         --predicate "subsystem == \"$PAQUET\" AND processID == $PID" 2>/dev/null | grep -qF -- "$motif"; then
      sleep "${3:-5}"
      return 0
    fi
    sleep 3
  done
  echo "::warning::« $motif » absent du journal au bout de ${2:-120} s (processus $PID)"
}
capture() { xcrun simctl io "$UDID" screenshot "$SORTIE/$1.png"; }

ouvrir
attendre "page :"
capture 1-accueil

n=2
for onglet in agenda resultats lieux rappels; do
  ouvrir -adresse "/?onglet=$onglet"
  attendre "page :"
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
# le serveur vu de cette machine : les pages PHP répondent-elles à une machine de GitHub ?
{
  for u in evenements.json "api.php?quoi=cle" "flux.php?id=$ID"; do
    for ua in "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1" curl/8; do
      printf '%s [%s] : ' "$u" "${ua:0:20}"
      curl -s -o /dev/null -w '%{http_code}\n' --max-time 20 -A "$ua" "https://caluire-et-sortir.fr/$u" || echo "échec (code $?)"
    done
  done
} | tee "$SORTIE/reseau.txt"

# l'ajout à Calendrier par le serveur (journal seulement), puis sans le serveur, avec une capture de la fiche remplie ;
# la fiche de Calendrier et la feuille de partage s'affichent dans un autre processus d'iOS, plus lent à se remplir
if [ -n "$ID" ]; then
  ouvrir -essai "agenda:$ID"
  attendre "réseau :" 90 2
fi
ouvrir -essai agenda-local
attendre "fiche d'ajout" 120 12
capture "$n-ajout-agenda"
n=$((n + 1))

# Les boutons d'un rappel, « Agenda » et « Itinéraire » : iOS ne laisse pas toucher une notification depuis la ligne de
# commande, l'appli fait donc comme si le bouton venait de l'être (-essai bouton:...). « Agenda », appli fermée puis
# appli ouverte : la page du rendez-vous s'affiche, puis le rendez-vous part vers la fiche d'ajout de Calendrier.
# « Itinéraire », appli fermée : la carte s'ouvre quand l'appli arrive au premier plan (dans Safari ici, le simulateur
# n'a pas d'appli de cartes de Google). Captures sans numéro : celles d'après gardent le leur.
journal_a() { # le journal de l'appli lancée contient-il ce texte ?
  local lignes
  lignes=$(xcrun simctl spawn "$UDID" log show --last 5m --style compact \
    --predicate "subsystem == \"$PAQUET\" AND processID == $PID" 2>/dev/null || true)
  grep -qF -- "$1" <<< "$lignes"
}
ECHEC_BOUTONS=0
if [ -n "$ID" ]; then
  ouvrir -essai "bouton:agenda:$ID"
  attendre "notification : agenda demandé" 120 12
  if ! journal_a "notification : agenda demandé"; then
    echo "::error::Bouton « Agenda », appli fermée : le rendez-vous n'est pas parti vers Calendrier."
    ECHEC_BOUTONS=1
  fi
  capture bouton-agenda
  ouvrir -essai "bouton-ouverte:agenda:$ID"
  attendre "notification : agenda demandé" 120 8
  if ! journal_a "notification : agenda demandé"; then
    echo "::error::Bouton « Agenda », appli ouverte : le rendez-vous n'est pas parti vers Calendrier."
    ECHEC_BOUTONS=1
  fi
  ouvrir -essai "bouton:itineraire:$ID"
  attendre "carte :" 60 8
  if ! journal_a "carte : ouverte"; then
    echo "::error::Bouton « Itinéraire » : la carte ne s'est pas ouverte."
    ECHEC_BOUTONS=1
  fi
  capture bouton-itineraire
else
  echo "::warning::aucun rendez-vous lu sur le site : les boutons d'un rappel ne sont pas essayés"
fi

ouvrir -essai partage
attendre "feuille demandée" 120 10
capture "$n-partage"
n=$((n + 1))

# le widget de l'écran d'accueil : iOS ne laisse pas le poser depuis la ligne de commande ; l'appli le dessine elle-même
# (petit, moyen, grand ; clair et sombre) avec les données en ligne, puis on relève les images dans ses Documents
ouvrir -essai widget
attendre "widget : aperçus" 120 2
DONNEES=$(xcrun simctl get_app_container "$UDID" "$PAQUET" data 2>/dev/null || true)
if [ -n "$DONNEES" ] && ls "$DONNEES"/Documents/widget-*.png >/dev/null 2>&1; then
  cp "$DONNEES"/Documents/widget-*.png "$SORTIE"/
else
  echo "::warning::aperçus du widget absents"
fi
# l'onglet Widget de la page, qui n'existe que dans les applis
ouvrir -adresse "/?onglet=widget"
attendre "page :"
capture "$n-widget"
n=$((n + 1))

# un jeton d'Apple (le simulateur n'en obtient pas toujours : le journal le dit)
ouvrir -essai jeton
attendre "page :" 120 10

# La taille du texte réglée sur l'iPhone, que l'appli passe à la page : au plus grand réglage ordinaire, puis au plus
# grand réglage d'accessibilité, où la page s'arrête au double. La taille lue est celle de la racine de la page, en px
# (16 au réglage d'origine), écrite au journal par l'appli.
texte_de_la_page() {
  xcrun simctl spawn "$UDID" log show --last 5m --style compact \
    --predicate "subsystem == \"$PAQUET\" AND processID == $PID" 2>/dev/null \
    | grep -F 'page :' | tail -1 | sed -nE 's/.*texte[^0-9]*([0-9.]+)px.*/\1/p'
}
ECHEC_TEXTE=0
for reglage in extra-extra-extra-large:18:26 accessibility-extra-extra-extra-large:31:33; do
  IFS=: read -r taille mini maxi <<< "$reglage"
  if xcrun simctl ui "$UDID" content_size "$taille"; then
    ouvrir -adresse "/?onglet=agenda"
    attendre "page :"
    capture "$n-texte-$taille"
    n=$((n + 1))
    lu=$(texte_de_la_page || true)
    echo "Taille du texte « $taille » : la racine de la page mesure ${lu:-?} px"
    if ! python3 -c "import sys; sys.exit(0 if $mini <= float('${lu:-0}') <= $maxi else 1)"; then
      echo "::error::Taille du texte « $taille » : ${lu:-?} px lus dans la page, entre $mini et $maxi attendus."
      ECHEC_TEXTE=1
    fi
  else
    echo "::warning::ce simulateur ne sait pas régler la taille du texte ($taille)"
  fi
done
xcrun simctl ui "$UDID" content_size large || true

xcrun simctl ui "$UDID" appearance dark || true
ouvrir
attendre "page :"
capture "$n-accueil-sombre"

xcrun simctl spawn "$UDID" log show --last 40m --style compact \
  --predicate 'subsystem == "fr.caluireetsortir.app"' > "$SORTIE/journal.txt" || true
echo "--- journal de l'appli ---"
cat "$SORTIE/journal.txt"
if [ "$ECHEC_TEXTE" -ne 0 ]; then
  echo "::error::La page n'a pas suivi la taille du texte de l'iPhone (voir plus haut)."
  exit 1
fi
if [ "$ECHEC_BOUTONS" -ne 0 ]; then
  echo "::error::Les boutons d'un rappel n'ont pas fait ce qu'ils doivent (voir plus haut)."
  exit 1
fi
