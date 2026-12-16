#!/bin/bash
# 13 - WEB-01, ERP-01, DB-01 : dépôt Borg chiffré sur OPS-01, première sauvegarde, minuteur de 10 min
# Prérequis : 12 lancé, puis 11b lancé sur OPS-01 avec la clé de cette machine.
# À lancer sur chaque VM : sudo bash 13-borg-init.sh
set -e
H=$(hostname -s | tr 'A-Z' 'a-z')
export BORG_REPO="ssh://borg@10.10.10.20/srv/borg/$H"
export BORG_PASSCOMMAND="cat /root/.borg-passphrase"
export BORG_RSH="ssh -i /root/.ssh/borg_ed25519 -o BatchMode=yes"
borg info >/dev/null 2>&1 || borg init --encryption=repokey-blake2
/usr/local/sbin/sauvegarde-borg
systemctl enable --now sauvegarde-borg.timer
borg list --last 3
systemctl list-timers sauvegarde-borg.timer --no-pager
