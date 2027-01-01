#!/usr/bin/env bash
# Essai de l'appli « On sort » dans le simulateur d'un iPhone 6,9 pouces (iphone.sh, à côté) : le premier lancement et son choix des
# villes, une capture par onglet une fois les villes choisies, l'écran du widget, l'ajout d'un rendez-vous à Calendrier, les
# boutons d'un rappel (« Agenda » et « Itinéraire »), la feuille de partage, les aperçus du widget de l'écran d'accueil, la taille du
# texte de l'iPhone passée à la page, le mode sombre, l'appli ouverte sans réseau, puis le journal de l'appli.
# Il s'arrête en échec si l'appli propose Caluire, si la page ne trouve pas son pont, ou si elle croit avoir des notifications
# alors que l'appli n'a pas sa clé chez Apple (NotificationsApple, dans App/Info.plist).
# Chaque écran est une ouverture de l'appli avec ses arguments d'essai (-adresse, -essai, -essai-villes), compris par les versions
# d'essai seulement : une adresse onsort:// lancée de l'extérieur ferait apparaître une confirmation d'iOS.
# Ce qui se touche du doigt, le widget posé compris : au-doigt/lancer.sh. Change /etc/hosts le temps d'un essai : sur une machine
# de GitHub, pas sur un Mac à soi.
# Le modèle : outils/simulateur.sh de Caluire-et-Sortir, à côté dans ce dépôt.
# Usage : outils/simulateur.sh <dossier de l'appli .app> <dossier des captures>
set -euo pipefail
APPLI="$1"
SORTIE="$2"
PAQUET=fr.onsorta.app
SITE=https://onsorta.fr/appli/
VILLES=(-essai-villes "ecully:rillieux-la-pape:sathonay-camp")
mkdir -p "$SORTIE"
ECHECS=0
echec() { echo "::error::$1"; ECHECS=$((ECHECS + 1)); }

UDID=$("$(dirname "$0")/iphone.sh")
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
lignes() { # le journal de l'appli lancée
  xcrun simctl spawn "$UDID" log show --last 5m --style compact \
    --predicate "subsystem == \"$PAQUET\" AND processID == $PID" 2>/dev/null || true
}
# attend qu'une ligne du journal de l'appli lancée contienne le motif (au plus $2 secondes), puis laisse $3 secondes
# à l'affichage : un Mac lent met plus de 30 secondes à charger la page, une pause fixe capturait un écran vide. Juste après
# son démarrage, l'iPhone simulé finit de s'installer : la première page y prend plusieurs minutes (essai du 01/01/2027)
attendre() {
  local motif="$1" fin=$((SECONDS + ${2:-240})) dit
  while [ "$SECONDS" -lt "$fin" ]; do
    dit=$(lignes)
    if grep -qF -- "$motif" <<< "$dit"; then
      sleep "${3:-5}"
      return 0
    fi
    sleep 3
  done
  echo "::warning::« $motif » absent du journal au bout de ${2:-240} s (processus $PID)"
}
journal_a() { local dit; dit=$(lignes); grep -qF -- "$1" <<< "$dit"; }
capture() { xcrun simctl io "$UDID" screenshot "$SORTIE/$1.png"; }
# ce que la page dit d'elle à son ouverture (VueAgenda, diagnostic) : vérifié par une expression Python, « p » la page
page() {
  local dit
  dit=$(lignes)
  python3 - "$1" "$2" <(printf '%s\n' "$dit") <<'PY' || echec "$1"
import json, sys
quoi, regle, journal = sys.argv[1:4]
vues = [l.split("page :", 1)[1].strip() for l in open(journal, encoding="utf-8") if "page :" in l]
p = json.loads(vues[-1]) if vues else None
bon = p is not None and eval(regle, {"p": p})
print(("OK    " if bon else "ECHEC ") + quoi + ("" if bon else f" : {p}"))
sys.exit(0 if bon else 1)
PY
}

# 1. Le premier lancement : le choix des villes, et Caluire n'y est pas
ouvrir
attendre "page :" 900 8
page "le choix des villes s'ouvre, sans Caluire" 'p["choix"] and len(p["villes"]) >= 9 and "caluire" not in p["villes"]'
page "la page a son pont, pas de notifications, et l'appli compte pour installée" 'p["pont"] and not p["push"] and p["permission"] is None and p["installee"]'
capture 1-choix-des-villes

# 2. Les villes choisies : une capture par onglet
ouvrir "${VILLES[@]}"
attendre "page :"
page "les villes choisies restent, l'accueil s'ouvre" 'not p["choix"] and p["choisies"] == ["ecully", "rillieux-la-pape", "sathonay-camp"]'
capture 2-accueil
n=3
for onglet in agenda resultats lieux rappels reglages widget; do
  ouvrir "${VILLES[@]}" -adresse "?onglet=$onglet"
  attendre "page :"
  capture "$n-$onglet"
  n=$((n + 1))
done
# un réglage gardé d'une ouverture à l'autre, sans argument d'essai
ouvrir
attendre "page :"
page "fermée puis rouverte, l'appli retrouve ses villes" 'not p["choix"] and p["choisies"] == ["ecully", "rillieux-la-pape", "sathonay-camp"]'

# 3. Un rendez-vous ouvert dans la fiche d'ajout de Calendrier
ID=$(curl -sSf --max-time 20 "${SITE}evenements.json" | python3 -c '
import json, sys
try:
    liste = json.load(sys.stdin).get("evenements") or []
except Exception:
    liste = []
ids = [str(e["id"]) for e in liste if isinstance(e, dict) and e.get("id") and e.get("debut") and e.get("titre") and "ecully" in (e.get("villes") or [])]
print(ids[0] if ids else "")') || ID=""
# le serveur vu de cette machine : il arrive que son pare-feu ferme les pages PHP aux machines de GitHub, pas les fichiers fixes
{
  for u in evenements.json widget.json "api.php?quoi=cle" "flux.php?id=$ID"; do
    printf '%s : ' "$u"
    curl -s -o /dev/null -w '%{http_code}\n' --max-time 20 "$SITE$u" || echo "échec (code $?)"
  done
} | tee "$SORTIE/reseau.txt"
if [ -n "$ID" ]; then
  ouvrir "${VILLES[@]}" -adresse "?e=$ID"
  attendre "page :" 120 6
  capture "$n-fiche"
  n=$((n + 1))
  ouvrir "${VILLES[@]}" -essai "agenda:$ID"
  attendre "réseau :" 90 8
  if journal_a '"flux":"200'; then
    journal_a "agenda : fiche d'ajout ouverte" || echec "« Agenda » : le rendez-vous lu sur le serveur n'a pas ouvert la fiche d'ajout"
    capture "$n-agenda-du-serveur"
    n=$((n + 1))
  else
    echo "::warning::le serveur ne répond pas à cette machine : « Agenda » n'est essayé que sans lui"
  fi
fi
ouvrir "${VILLES[@]}" -essai agenda-local
attendre "fiche d'ajout" 120 12
journal_a "fiche d'ajout ouverte" || echec "la fiche d'ajout de Calendrier ne s'est pas ouverte"
capture "$n-ajout-agenda"
n=$((n + 1))

# 4. Les boutons d'un rappel : iOS ne laisse pas toucher une notification depuis la ligne de commande, l'appli fait donc comme
# si le bouton venait de l'être. « Agenda », appli fermée puis ouverte ; « Itinéraire », appli fermée
if [ -n "$ID" ]; then
  ouvrir "${VILLES[@]}" -essai "bouton:agenda:$ID"
  attendre "notification : agenda demandé" 120 12
  journal_a "notification : agenda demandé" || echec "Bouton « Agenda », appli fermée : le rendez-vous n'est pas parti vers Calendrier."
  capture bouton-agenda
  ouvrir "${VILLES[@]}" -essai "bouton-ouverte:agenda:$ID"
  attendre "notification : agenda demandé" 120 8
  journal_a "notification : agenda demandé" || echec "Bouton « Agenda », appli ouverte : le rendez-vous n'est pas parti vers Calendrier."
  ouvrir "${VILLES[@]}" -essai "bouton:itineraire:$ID"
  attendre "carte :" 60 8
  journal_a "carte : ouverte" || echec "Bouton « Itinéraire » : la carte ne s'est pas ouverte."
  capture bouton-itineraire
else
  echo "::warning::aucun rendez-vous lu sur le site : les boutons d'un rappel ne sont pas essayés"
fi

# 5. La feuille de partage, et un autre site ouvert par-dessus l'appli
ouvrir "${VILLES[@]}" -essai partage
attendre "feuille demandée" 120 10
capture "$n-partage"
n=$((n + 1))
ouvrir "${VILLES[@]}" -essai ailleurs
attendre "page :" 120 10
capture "$n-autre-site"
n=$((n + 1))

# 6. Le widget de l'écran d'accueil : iOS ne laisse pas le poser depuis la ligne de commande ; l'appli le dessine elle-même
# (petit, moyen, grand ; clair et sombre) avec les données en ligne, puis on relève les images dans ses Documents
ouvrir "${VILLES[@]}" -essai widget
attendre "widget : aperçus" 120 2
journal_a "données lues" || echec "le widget n'a pas lu widget.json"
if journal_a ", 0 rendez-vous, "; then echec "le widget ne montre aucun rendez-vous de ses trois villes"; fi
DONNEES=$(xcrun simctl get_app_container "$UDID" "$PAQUET" data 2>/dev/null || true)
if [ -n "$DONNEES" ] && ls "$DONNEES"/Documents/widget-*.png >/dev/null 2>&1; then
  cp "$DONNEES"/Documents/widget-*.png "$SORTIE"/
else
  echec "aperçus du widget absents"
fi

# 7. La taille du texte réglée sur l'iPhone, que l'appli passe à la page : au plus grand réglage ordinaire, puis au plus grand
# réglage d'accessibilité, où la page s'arrête au double (16 px au réglage d'origine)
for reglage in extra-extra-extra-large:18:26 accessibility-extra-extra-extra-large:31:33; do
  IFS=: read -r taille mini maxi <<< "$reglage"
  if xcrun simctl ui "$UDID" content_size "$taille"; then
    ouvrir "${VILLES[@]}" -adresse "?onglet=agenda"
    attendre "page :"
    capture "$n-texte-$taille"
    n=$((n + 1))
    page "taille du texte « $taille » : la page la suit" "$mini <= float(p['texte'].removesuffix('px')) <= $maxi"
  else
    echo "::warning::ce simulateur ne sait pas régler la taille du texte ($taille)"
  fi
done
xcrun simctl ui "$UDID" content_size large || true

# 8. Le mode sombre
xcrun simctl ui "$UDID" appearance dark || true
ouvrir "${VILLES[@]}"
attendre "page :"
capture "$n-accueil-sombre"

# 9. Sans réseau : le nom du site ne mène plus nulle part, le temps de cet essai. L'appli déjà ouverte une fois montre son dernier agenda ;
# celle qu'on vient d'installer le dit, et propose de réessayer
sans_reseau() { echo "0.0.0.0 onsorta.fr" | sudo tee -a /etc/hosts > /dev/null; sudo dscacheutil -flushcache || true; sudo killall -HUP mDNSResponder || true; sleep 3; }
avec_reseau() { sudo sed -i '' '/^0\.0\.0\.0 onsorta\.fr$/d' /etc/hosts; sudo dscacheutil -flushcache || true; sudo killall -HUP mDNSResponder || true; }
xcrun simctl ui "$UDID" appearance light || true
trap avec_reseau EXIT
sans_reseau
if curl -s -o /dev/null --max-time 10 "$SITE"; then echec "le site répond encore : l'essai sans réseau ne dirait rien"; fi
ouvrir "${VILLES[@]}"
attendre "page :" 120 6
page "sans réseau, le dernier agenda s'ouvre" 'not p["choix"] and p["controle"] and p["affiches"] > 0 and p["choisies"] == ["ecully", "rillieux-la-pape", "sathonay-camp"]'
capture sans-reseau
xcrun simctl uninstall "$UDID" "$PAQUET"
xcrun simctl install "$UDID" "$APPLI"
ouvrir -essai reessayer
attendre "page non chargée" 90 3
journal_a "page non chargée" || echec "tout juste installée et sans réseau, l'appli ne dit pas qu'elle n'a rien pu ouvrir"
capture sans-reseau-premiere-fois
avec_reseau
trap - EXIT
attendre "page :" 90 6
page "le réseau revenu, « Réessayer » ouvre le choix des villes" 'p["choix"] and len(p["villes"]) >= 9'

xcrun simctl spawn "$UDID" log show --last 60m --style compact \
  --predicate "subsystem == \"$PAQUET\"" > "$SORTIE/journal.txt" || true
echo "--- journal de l'appli ---"
cat "$SORTIE/journal.txt"
if [ "$ECHECS" -ne 0 ]; then
  echo "::error::$ECHECS point(s) de l'appli ne font pas ce qu'ils doivent (voir plus haut)."
  exit 1
fi
