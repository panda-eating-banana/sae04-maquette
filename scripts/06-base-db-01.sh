#!/bin/bash
# 06 - Configuration de base de DB-01 (Debian 13), à lancer en SSH depuis WS2025 :
#   ssh sae@10.10.30.11   puis   sudo bash 06-base-db-01.sh
# - outils Hyper-V (KVP, arrêt propre), heure synchronisée sur FW-01 (flux F8)
# - SSH par clé uniquement, connexion root interdite (flux F3)
# - disque de données (20 Go, détecté par sa taille) monté sur /srv/donnees, avec /var/lib/mysql
#   et /var/lib/postgresql rattachés par montage bind (aucune config SGBD modifiée)
set -e
apt-get install -y hyperv-daemons systemd-timesyncd
mkdir -p /etc/systemd/timesyncd.conf.d
printf "[Time]\nNTP=10.10.30.254\n" > /etc/systemd/timesyncd.conf.d/fw-01.conf
systemctl restart systemd-timesyncd
printf "PasswordAuthentication no\nPermitRootLogin no\n" > /etc/ssh/sshd_config.d/10-sae.conf
systemctl reload ssh
# Le nom sda/sdb peut s'inverser d'un démarrage à l'autre sous Hyper-V :
# on cherche le disque de 20G et on ne le formate que s'il n'a aucune partition.
D=$(lsblk -dpno NAME,SIZE,TYPE | awk '$2=="20G" && $3=="disk" {print $1}')
if [ -n "$D" ] && [ -z "$(lsblk -no NAME "$D" | sed 1d)" ]; then echo "$D OK"; else echo "disque de données introuvable ou non vide : arret"; exit 1; fi
printf "label: gpt\n,,L\n" | sfdisk -q "$D"
udevadm settle
mkfs.ext4 -q -L donnees "${D}1"
mkdir -p /srv/donnees /var/lib/mysql /var/lib/postgresql
echo "LABEL=donnees /srv/donnees ext4 defaults 0 2" >> /etc/fstab
mount /srv/donnees
mkdir -p /srv/donnees/mysql /srv/donnees/postgresql
echo "/srv/donnees/mysql /var/lib/mysql none bind 0 0" >> /etc/fstab
echo "/srv/donnees/postgresql /var/lib/postgresql none bind 0 0" >> /etc/fstab
systemctl daemon-reload
mount -a
findmnt -t ext4
