#!/bin/bash
# 11 - OPS-01 : journaux centralisés (rsyslog, flux F6) + dépôt de sauvegardes Borg (flux F7)
# À lancer sur OPS-01 : sudo bash 11-ops-01.sh
set -e
apt-get install -y rsyslog borgbackup

# Disque de 40 Go -> /srv/borg (cherché par sa taille, formaté seulement s'il est vide)
if ! findmnt /srv/borg >/dev/null; then
  D=$(lsblk -dpno NAME,SIZE,TYPE | awk '$2=="40G" && $3=="disk" {print $1}')
  if [ -n "$D" ] && [ -z "$(lsblk -no NAME "$D" | sed 1d)" ]; then echo "$D OK"; else echo "disque de 40G introuvable ou non vide : arret"; exit 1; fi
  printf "label: gpt\n,,L\n" | sfdisk -q "$D"
  udevadm settle
  mkfs.ext4 -q -L borg "${D}1"
  mkdir -p /srv/borg
  grep -q "LABEL=borg" /etc/fstab || echo "LABEL=borg /srv/borg ext4 defaults 0 2" >> /etc/fstab
  systemctl daemon-reload
  mount /srv/borg
fi

# Compte borg : il ne peut lancer que "borg serve" en ajout seul (clés ajoutées par 11b)
id borg >/dev/null 2>&1 || adduser --system --group --home /srv/borg --shell /bin/bash borg
mkdir -p /srv/borg/.ssh
touch /srv/borg/.ssh/authorized_keys
chown -R borg:borg /srv/borg
chmod 700 /srv/borg/.ssh
chmod 600 /srv/borg/.ssh/authorized_keys

# Serveur rsyslog : reçoit en TCP 514, un dossier par machine
cat > /etc/rsyslog.d/10-serveur-central.conf <<'EOT'
module(load="imtcp")
template(name="ParHote" type="string" string="/var/log/central/%HOSTNAME%/%PROGRAMNAME%.log")
ruleset(name="distant") {
  action(type="omfile" dynaFile="ParHote" createDirs="on")
}
input(type="imtcp" port="514" ruleset="distant")
EOT
systemctl restart rsyslog
ss -tln | grep ':514 '
df -h /srv/borg
