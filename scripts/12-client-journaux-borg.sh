#!/bin/bash
# 12 - WEB-01, ERP-01, DB-01 : journaux envoyés à OPS-01 (flux F6) + préparation de Borg (flux F7)
# À lancer sur chaque VM : sudo bash 12-client-journaux-borg.sh
# Aucun secret ici : la clé SSH et la phrase de passe Borg sont générées sur la VM et y restent.
set -e
H=$(hostname -s | tr 'A-Z' 'a-z')
apt-get install -y rsyslog borgbackup

# --- Journaux : le journal systemd passe à rsyslog, qui renvoie tout à OPS-01 en TCP 514
mkdir -p /etc/systemd/journald.conf.d
printf "[Journal]\nForwardToSyslog=yes\n" > /etc/systemd/journald.conf.d/10-syslog.conf
systemctl restart systemd-journald
cat > /etc/rsyslog.d/90-vers-ops-01.conf <<'EOT'
# File d'attente sur disque : rien n'est perdu si OPS-01 est éteint un moment
action(type="omfwd" target="10.10.10.20" port="514" protocol="tcp"
       queue.type="LinkedList" queue.filename="vers_ops01" queue.saveOnShutdown="on"
       action.resumeRetryCount="-1")
EOT
systemctl restart rsyslog

# --- Borg : clé SSH dédiée (copie publique pour OPS-01) et phrase de passe locale
install -d -m 700 /root/.ssh
[ -f /root/.ssh/borg_ed25519 ] || ssh-keygen -q -t ed25519 -N "" -C "borg@$H" -f /root/.ssh/borg_ed25519
install -o sae -g sae -m 644 /root/.ssh/borg_ed25519.pub "/home/sae/borg-$H.pub"
grep -q "^10.10.10.20 " /root/.ssh/known_hosts 2>/dev/null || ssh-keyscan -t ed25519 10.10.10.20 >> /root/.ssh/known_hosts
[ -f /root/.borg-passphrase ] || ( umask 077; tr -dc 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789' </dev/urandom | head -c 32 > /root/.borg-passphrase )

# --- Script de sauvegarde (le contenu dépend de la machine)
cat > /usr/local/sbin/sauvegarde-borg <<'EOT'
#!/bin/bash
# Sauvegarde Borg vers OPS-01 (flux F7), lancée par sauvegarde-borg.timer
set -euo pipefail
H=$(hostname -s | tr 'A-Z' 'a-z')
export BORG_REPO="ssh://borg@10.10.10.20/srv/borg/$H"
export BORG_PASSCOMMAND="cat /root/.borg-passphrase"
export BORG_RSH="ssh -i /root/.ssh/borg_ed25519 -o BatchMode=yes"
case "$H" in
  *db*)
    install -d -m 700 /var/backups/sae
    mariadb-dump --single-transaction --routines --triggers prestashop > /var/backups/sae/prestashop.sql
    runuser -u postgres -- pg_dump -Fc odoo > /var/backups/sae/odoo.dump
    CHEMINS="/var/backups/sae /etc/mysql /etc/postgresql" ;;
  *erp*) CHEMINS="/var/lib/odoo /etc/odoo /etc/nginx" ;;
  *web*) CHEMINS="/var/www/prestashop /etc/apache2 /etc/php" ;;
  *) echo "machine inconnue : $H"; exit 1 ;;
esac
borg create --compression zstd --stats "::$H-{now:%Y-%m-%dT%H:%M:%S}" $CHEMINS
logger -t sauvegarde-borg "OK : archive de $H envoyee sur OPS-01"
EOT
chmod 700 /usr/local/sbin/sauvegarde-borg

cat > /etc/systemd/system/sauvegarde-borg.service <<'EOT'
[Unit]
Description=Sauvegarde Borg vers OPS-01
Wants=network-online.target
After=network-online.target
[Service]
Type=oneshot
Nice=10
ExecStart=/usr/local/sbin/sauvegarde-borg
EOT
cat > /etc/systemd/system/sauvegarde-borg.timer <<'EOT'
[Unit]
Description=Sauvegarde Borg toutes les 10 minutes (cycle accéléré du test T6)
[Timer]
OnCalendar=*:0/10
Persistent=true
[Install]
WantedBy=timers.target
EOT
systemctl daemon-reload

logger -t test-f6 "Test des journaux depuis $H"
echo "12 OK sur $H : cle publique dans /home/sae/borg-$H.pub"
