#!/bin/bash
# 07b - DB-01 : nouveaux mots de passe des comptes applicatifs + skip-name-resolve
# (mots de passe sans caractères ambigus I/l/O/0/1 ; jamais écrits dans les documents)
set -e
gen() { tr -dc 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789' </dev/urandom | head -c 24; }
P1=$(gen); P2=$(gen)
( umask 077; printf "PRESTASHOP_DB_PASS=%s\nODOO_DB_PASS=%s\n" "$P1" "$P2" > /root/secrets-bdd.txt )
printf "[mariadbd]\nbind-address = 10.10.30.11\nskip-name-resolve\n" > /etc/mysql/mariadb.conf.d/60-sae.cnf
systemctl restart mariadb
mariadb -e "ALTER USER 'prestashop'@'10.10.20.11' IDENTIFIED BY '$P1';"
su - postgres -c "psql -q -c \"ALTER ROLE odoo PASSWORD '$P2';\""
echo "Mots de passe changés. Pour les afficher : sudo cat /root/secrets-bdd.txt"
