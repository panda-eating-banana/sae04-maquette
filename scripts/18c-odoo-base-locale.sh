#!/bin/bash
# 18c - Rejeu de l'installation d'Odoo sur une VM de test, avec PostgreSQL sur la meme VM.
# A lancer apres 08, avec le script 10 dans le meme dossier :
#   sudo bash 18c-odoo-base-locale.sh <fichier des secrets>
# Le script 10 est lance tel quel, sauf l'adresse de la base (10.10.30.11 devient 127.0.0.1).
# Le mot de passe est genere dans le fichier des secrets (lisible par root seulement), jamais affiche.
set -e
SECRETS="$1"
DOSSIER=$(cd "$(dirname "$0")" && pwd)
if [ -z "$SECRETS" ]; then echo "Usage : sudo bash $0 <fichier des secrets>"; exit 1; fi
if [ ! -f "$DOSSIER/10-erp-01.sh" ]; then echo "10-erp-01.sh introuvable dans $DOSSIER"; exit 1; fi

etape() { echo "[$(date '+%d/%m/%Y %H:%M:%S')] $*"; }
gen() { tr -dc A-Za-z0-9 </dev/urandom | head -c 24; }

etape "PostgreSQL local, compte et base odoo"
apt-get install -y postgresql
if [ ! -f "$SECRETS" ]; then
  ( umask 077; printf "ODOO_DB_PASS=%s\n" "$(gen)" > "$SECRETS" )
fi
. "$SECRETS"
PGV=$(ls /etc/postgresql | sort -V | tail -1)
HBA=/etc/postgresql/$PGV/main/pg_hba.conf
# Meme regle que sur DB-01, pour l'adresse locale ; placee en premier pour etre utilisee
REGLE="hostssl odoo,postgres odoo 127.0.0.1/32 scram-sha-256"
grep -qxF "$REGLE" "$HBA" || sed -i "1i $REGLE" "$HBA"
systemctl restart postgresql
su - postgres -c "psql -q -v ON_ERROR_STOP=1" <<EOT
DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'odoo') THEN
    CREATE ROLE odoo LOGIN PASSWORD '$ODOO_DB_PASS';
  END IF;
END \$\$;
EOT
su - postgres -c "psql -lqt | cut -d'|' -f1 | grep -qw odoo || createdb -O odoo -E UTF8 -T template0 odoo"

etape "Script 10 (Odoo et nginx)"
COPIE=$(mktemp)
sed 's/^db_host = 10\.10\.30\.11$/db_host = 127.0.0.1/' "$DOSSIER/10-erp-01.sh" > "$COPIE"
echo "Lignes modifiees dans le script 10 : $(diff "$DOSSIER/10-erp-01.sh" "$COPIE" | grep -c '^>' || true)"
printf '%s\n' "$ODOO_DB_PASS" | bash "$COPIE"
rm -f "$COPIE"
etape "Termine"
