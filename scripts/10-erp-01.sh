#!/bin/bash
# 10 - Odoo 20 Community (paquet officiel nightly.odoo.com) + nginx sur ERP-01
# Usage (sur ERP-01) : sudo bash 10-erp-01.sh
# Demande le mot de passe PostgreSQL du compte odoo (sur DB-01 : sudo cat /root/secrets-bdd.txt).
# Odoo n'écoute que sur 127.0.0.1 (8069/8072), nginx publie en HTTPS (flux F2), list_db = False.
set -e
apt-get install -y gpg curl nginx ssl-cert postgresql-client
curl -fsSL https://nightly.odoo.com/odoo.key | gpg --dearmor --yes -o /usr/share/keyrings/odoo-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/odoo-archive-keyring.gpg] https://nightly.odoo.com/20.0/nightly/deb/ ./" \
  > /etc/apt/sources.list.d/odoo.list
apt-get update
# --no-install-recommends : pas de serveur PostgreSQL local, la base est sur DB-01
apt-get install -y --no-install-recommends odoo
# python3-phonenumbers : demandé par le module de comptabilité française (l10n_fr_account)
apt-get install -y python3-phonenumbers
systemctl stop odoo

read -r -s -p "Mot de passe PostgreSQL du compte odoo : " ODOO_DB_PASS; echo
ADMIN_PASS=$(tr -dc A-Za-z0-9 </dev/urandom | head -c 24)
cat > /etc/odoo/odoo.conf <<EOT
[options]
db_host = 10.10.30.11
db_port = 5432
db_user = odoo
db_password = $ODOO_DB_PASS
db_name = odoo
list_db = False
admin_passwd = $ADMIN_PASS
proxy_mode = True
http_interface = 127.0.0.1
http_port = 8069
gevent_port = 8072
workers = 2
max_cron_threads = 1
data_dir = /var/lib/odoo
logfile = /var/log/odoo/odoo-server.log
without_demo = all
EOT
chown odoo:odoo /etc/odoo/odoo.conf
chmod 640 /etc/odoo/odoo.conf

# Initialisation de la base (teste aussi le flux F5 vers DB-01)
runuser -u odoo -- odoo -c /etc/odoo/odoo.conf -d odoo -i base --stop-after-init
systemctl start odoo

cat > /etc/nginx/sites-available/odoo <<'EOT'
map $http_upgrade $connection_upgrade { default upgrade; '' close; }
upstream odoo { server 127.0.0.1:8069; }
upstream odoochat { server 127.0.0.1:8072; }
server {
    listen 80;
    server_name _;
    return 301 https://$host$request_uri;
}
server {
    listen 443 ssl;
    server_name _;
    ssl_certificate /etc/ssl/certs/ssl-cert-snakeoil.pem;
    ssl_certificate_key /etc/ssl/private/ssl-cert-snakeoil.key;
    client_max_body_size 64m;
    proxy_read_timeout 720s;
    proxy_connect_timeout 720s;
    proxy_send_timeout 720s;
    location /websocket {
        proxy_pass http://odoochat;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_set_header X-Forwarded-Host $http_host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Real-IP $remote_addr;
    }
    location / {
        proxy_pass http://odoo;
        proxy_redirect off;
        proxy_set_header X-Forwarded-Host $http_host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
EOT
ln -sf /etc/nginx/sites-available/odoo /etc/nginx/sites-enabled/odoo
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx
sleep 5
ss -tln | grep -E ':(80|443|8069|8072) '
echo "Mot de passe maître Odoo enregistré dans /etc/odoo/odoo.conf (admin_passwd)."
