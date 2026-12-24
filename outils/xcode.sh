#!/usr/bin/env bash
# Choisit le Xcode le plus récent de ce Mac de GitHub, hors versions d'essai d'Apple, et le dit au journal.
# Bêtas et versions candidates y ont aussi un nom ordinaire (Xcode_27.3.app, un lien vers
# Xcode_27.3_Release_Candidate.app) : on regarde où mène le lien.
# Sert aux deux actions de ce dépôt et à la fabrication signée. Le bash des Mac est vieux (3.2) : pas de « case » dans $(...).
# Usage : outils/xcode.sh
set -euo pipefail
MINIMUM=26   # exigé par Apple depuis le 28/04/2026
BIENTOT=27   # exigé par Apple à partir d'avril 2027 (avis ITMS-90725)

versions() { # une ligne par version définitive : numéro, puis dossier
  local appli vrai numero
  for appli in /Applications/Xcode_*.app; do
    vrai=$(basename "$(readlink -f "$appli")" .app)
    numero=${vrai#Xcode_}
    if [[ "$numero" =~ ^[0-9.]+$ ]]; then echo "$numero /Applications/$vrai.app"; fi
  done
}

for appli in /Applications/Xcode*.app; do
  vrai=$(readlink -f "$appli")
  if [ "$vrai" = "$appli" ]; then echo "$appli"; else echo "$appli -> $(basename "$vrai")"; fi
done
choix=$(versions | sort -V | tail -1 | cut -d' ' -f2)
if [ -n "$choix" ]; then sudo xcode-select -s "$choix"; fi
xcodebuild -version
majeur=$(xcodebuild -version | sed -nE '1s/^Xcode ([0-9]+).*/\1/p')
if [ "$majeur" -lt "$MINIMUM" ]; then
  echo "::error::Xcode $majeur sur cette machine, Apple demande Xcode $MINIMUM ou plus."
  exit 1
fi
if [ "$majeur" -lt "$BIENTOT" ]; then
  echo "::warning::Xcode $majeur sur cette machine : Apple demandera Xcode $BIENTOT à partir d'avril 2027. Prendre la machine xcode-27."
fi
