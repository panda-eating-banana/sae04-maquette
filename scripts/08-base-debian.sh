#!/bin/bash
# 08 - Configuration de base de WEB-01, ERP-01 et OPS-01 (Debian 13)
# Prérequis : clé SSH de WS2025 copiée sur la VM (sinon on se bloque dehors).
# À lancer sur chaque VM : sudo bash 08-base-debian.sh
# - outils Hyper-V, heure synchronisée sur FW-01 (sa passerelle, flux F8)
# - SSH par clé uniquement, connexion root interdite (flux F3)
set -e
GW=$(ip -4 route show default | cut -d" " -f3)
apt-get install -y hyperv-daemons systemd-timesyncd
mkdir -p /etc/systemd/timesyncd.conf.d
printf "[Time]\nNTP=%s\n" "$GW" > /etc/systemd/timesyncd.conf.d/fw-01.conf
systemctl restart systemd-timesyncd
printf "PasswordAuthentication no\nPermitRootLogin no\n" > /etc/ssh/sshd_config.d/10-sae.conf
systemctl reload ssh
echo "Base OK, NTP=$GW"
