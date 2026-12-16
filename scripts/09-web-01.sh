#!/bin/bash
# 09 - Apache 2.4 + PHP-FPM 8.4 + PrestaShop 9.2.1 sur WEB-01
# Usage (sur WEB-01) : sudo bash 09-web-01.sh ~/prestashop.zip
# Le zip officiel est téléchargé depuis prestashop.com/versions puis copié par scp.
# Ensuite : installation web depuis WS2025 sur https://boutique.sae.lan
# (base 10.10.30.11 / prestashop / prestashop, mot de passe dans /root/secrets-bdd.txt de DB-01).
set -e
ZIP="$1"
if [ -z "$ZIP" ] || [ ! -f "$ZIP" ]; then echo "Usage : sudo bash $0 <zip PrestaShop>"; exit 1; fi
apt-get install -y apache2 php-fpm php-cli php-curl php-gd php-intl php-mbstring php-mysql \
  php-xml php-zip php-bcmath unzip ssl-cert mariadb-client
PHPV=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
cat > "/etc/php/$PHPV/fpm/conf.d/99-prestashop.ini" <<EOT
memory_limit = 512M
upload_max_filesize = 16M
post_max_size = 16M
max_execution_time = 300
max_input_vars = 10000
EOT
systemctl restart "php$PHPV-fpm"
a2enmod -q proxy_fcgi setenvif rewrite ssl headers
a2enconf -q "php$PHPV-fpm"
a2dissite -q 000-default || true

# Fichiers de la boutique (le zip officiel contient un second zip prestashop.zip)
mkdir -p /var/www/prestashop
TMP=$(mktemp -d)
unzip -q "$ZIP" -d "$TMP"
if [ -f "$TMP/prestashop.zip" ]; then
  unzip -q -o "$TMP/prestashop.zip" -d /var/www/prestashop
else
  cp -a "$TMP"/. /var/www/prestashop/
fi
rm -rf "$TMP"
chown -R www-data:www-data /var/www/prestashop

# Site : HTTP redirigé vers HTTPS (flux F1), certificat autosigné pour la maquette
cat > /etc/apache2/sites-available/prestashop.conf <<'EOT'
<VirtualHost *:80>
    ServerName boutique.sae.lan
    RewriteEngine On
    RewriteRule ^ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]
</VirtualHost>
<VirtualHost *:443>
    ServerName boutique.sae.lan
    DocumentRoot /var/www/prestashop
    SSLEngine on
    SSLCertificateFile /etc/ssl/certs/ssl-cert-snakeoil.pem
    SSLCertificateKeyFile /etc/ssl/private/ssl-cert-snakeoil.key
    <Directory /var/www/prestashop>
        AllowOverride All
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/prestashop-error.log
    CustomLog ${APACHE_LOG_DIR}/prestashop-access.log combined
</VirtualHost>
EOT
a2ensite -q prestashop
apache2ctl configtest
systemctl reload apache2
ss -tln | grep -E ':(80|443) '
echo "Test du flux F4 (mot de passe MariaDB prestashop demandé) :"
mariadb -h 10.10.30.11 -u prestashop -p -e "SELECT 'F4 OK' AS test" prestashop
