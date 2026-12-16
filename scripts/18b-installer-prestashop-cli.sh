#!/bin/bash
# 18b - Installation de PrestaShop en ligne de commande, avec une base locale (VM de test).
# A lancer apres 08 et 09 :
#   sudo bash 18b-installer-prestashop-cli.sh <domaine ou IP> <nom de la boutique> <e-mail admin> <fichier des secrets>
# Les mots de passe sont generes dans le fichier des secrets (lisible par root seulement), jamais affiches.
set -e
DOMAINE="$1"; BOUTIQUE="$2"; EMAIL="$3"; SECRETS="$4"
if [ -z "$SECRETS" ]; then echo "Usage : sudo bash $0 <domaine> <boutique> <email admin> <fichier des secrets>"; exit 1; fi
RACINE=/var/www/prestashop
if [ ! -f "$RACINE/install/index_cli.php" ]; then echo "Dossier install absent : PrestaShop deja installe, ou script 09 non lance"; exit 1; fi

etape() { echo "[$(date '+%d/%m/%Y %H:%M:%S')] $*"; }
gen() { tr -dc A-Za-z0-9 </dev/urandom | head -c 24; }

etape "Base de donnees locale"
apt-get install -y mariadb-server
if [ ! -f "$SECRETS" ]; then
  ( umask 077; printf "DB_PASS=%s\nADMIN_PASS=%s\n" "$(gen)" "$(gen)" > "$SECRETS" )
fi
. "$SECRETS"
mariadb <<EOT
CREATE DATABASE IF NOT EXISTS prestashop CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'prestashop'@'localhost' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON prestashop.* TO 'prestashop'@'localhost';
FLUSH PRIVILEGES;
EOT

etape "Installation de PrestaShop"
cd "$RACINE/install"
# Sortie gardee dans un journal reserve a root ; seul le resultat est affiche
JOURNAL=/root/installation-prestashop.log
( umask 077; : > "$JOURNAL" )
if ! runuser -u www-data -- php -d memory_limit=512M index_cli.php \
  --language=fr --country=fr --timezone=Europe/Paris \
  --domain="$DOMAINE" --base_uri=/ --ssl=1 \
  --db_server=localhost --db_name=prestashop --db_user=prestashop --db_password="$DB_PASS" \
  --db_create=0 --db_clear=1 --prefix=ps_ \
  --name="$BOUTIQUE" --firstname=Admin --lastname=Boutique \
  --email="$EMAIL" --password="$ADMIN_PASS" \
  --fixtures=0 >> "$JOURNAL" 2>&1; then
  echo "ECHEC de l'installation, voir $JOURNAL"; exit 1
fi
grep -iE 'success|succ' "$JOURNAL" | tail -n 1 || true

etape "Suppression du dossier install, nouveau nom du dossier d'administration"
cd /
rm -rf "$RACINE/install"
if [ -d "$RACINE/admin" ]; then
  mv "$RACINE/admin" "$RACINE/admin$(gen | tr A-Z a-z | head -c 16)"
fi
ls "$RACINE" | grep -cE '^admin[0-9a-z]{10,}$' | sed "s/^/Dossiers d'administration renommes : /"
etape "Termine. Nom du dossier d'administration : sudo ls $RACINE"
