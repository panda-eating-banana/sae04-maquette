#!/bin/bash
# 11b - OPS-01 : autorise la clé Borg de chaque serveur, limitée à son propre dépôt et en ajout seul
# Les fichiers ~sae/borg-<hote>.pub sont copiés depuis WS2025 avant de lancer : sudo bash 11b-borg-cles.sh
set -e
AK=/srv/borg/.ssh/authorized_keys
for f in /home/sae/borg-*.pub; do
  h=$(basename "$f" .pub); h=${h#borg-}
  install -d -o borg -g borg -m 700 "/srv/borg/$h"
  k=$(cat "$f")
  grep -qF "$k" "$AK" || echo "command=\"borg serve --append-only --restrict-to-path /srv/borg/$h\",restrict $k" >> "$AK"
  echo "Clé autorisée pour $h -> /srv/borg/$h"
done
chown borg:borg "$AK"
