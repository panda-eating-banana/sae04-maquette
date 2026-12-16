#!/bin/bash
# 07 - MariaDB 11.8 et PostgreSQL 17 sur DB-01 (flux F4 et F5)
# À lancer sur DB-01 : sudo bash 07-bdd-db-01.sh
# Les mots de passe sont générés sur DB-01 et restent dans /root/secrets-bdd.txt
# (droits 600) : ils ne figurent dans aucun document ni script rendu.
set -e
apt-get install -y mariadb-server postgresql
chown mysql:mysql /var/lib/mysql
chown postgres:postgres /var/lib/postgresql

gen() { tr -dc 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789' </dev/urandom | head -c 24; }
SECRETS=/root/secrets-bdd.txt
if [ ! -f "$SECRETS" ]; then
  ( umask 077; printf "PRESTASHOP_DB_PASS=%s\nODOO_DB_PASS=%s\n" "$(gen)" "$(gen)" > "$SECRETS" )
fi
. "$SECRETS"

# MariaDB : écoute sur l'IP du réseau DONNÉES ; compte PrestaShop accepté seulement depuis WEB-01 (F4)
cat > /etc/mysql/mariadb.conf.d/60-sae.cnf <<EOT
[mariadbd]
bind-address = 10.10.30.11
skip-name-resolve
EOT
systemctl restart mariadb
mariadb <<EOT
CREATE DATABASE IF NOT EXISTS prestashop CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'prestashop'@'10.10.20.11' IDENTIFIED BY '$PRESTASHOP_DB_PASS';
GRANT ALL PRIVILEGES ON prestashop.* TO 'prestashop'@'10.10.20.11';
FLUSH PRIVILEGES;
EOT

# PostgreSQL : écoute sur l'IP DONNÉES ; odoo seulement depuis ERP-01, en TLS (F5).
# La base "postgres" est aussi autorisée : Odoo s'y connecte au démarrage pour vérifier que sa base existe.
PGV=$(ls /etc/postgresql | sort -V | tail -1)
PGDIR=/etc/postgresql/$PGV/main
echo "listen_addresses = 'localhost,10.10.30.11'" > "$PGDIR/conf.d/sae.conf"
grep -q "10.10.20.12/32" "$PGDIR/pg_hba.conf" || \
  echo "hostssl odoo,postgres odoo 10.10.20.12/32 scram-sha-256" >> "$PGDIR/pg_hba.conf"
systemctl restart postgresql
su - postgres -c "psql -q -v ON_ERROR_STOP=1" <<EOT
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'odoo') THEN
    CREATE ROLE odoo LOGIN PASSWORD '$ODOO_DB_PASS';
  END IF;
END \$\$;
EOT
su - postgres -c "psql -lqt | cut -d'|' -f1 | grep -qw odoo || createdb -O odoo -E UTF8 -T template0 odoo"

echo "--- Ports en écoute ---"
ss -tln | grep -E ':(3306|5432) '
echo "Mots de passe : sudo cat $SECRETS (à noter dans ton gestionnaire, pas dans les documents)"
