#!/bin/bash
# SAE3.AdminCloud.04 - Etape 17 (sur WEB-01, en root) : administration de PrestaShop reservee au reseau ADMIN
# Ajoute un bloc <Location> au site HTTPS. Peut etre relance sans risque : le bloc est alors remplace.
# Retour arriere : recopier la sauvegarde affichee a la fin sur prestashop.conf, puis systemctl reload apache2
set -euo pipefail
hostname; date
SITE=/etc/apache2/sites-available/prestashop.conf
RACINE=/var/www/prestashop

# Dossier d'administration : le seul dossier admin* avec un index.php, hors admin-api (interface pour programmes)
mapfile -t ADMINS < <(find "$RACINE" -mindepth 2 -maxdepth 2 -path "$RACINE/admin*/index.php" ! -path "$RACINE/admin-api/*" -printf '%h\n' | xargs -r -n1 basename)
[ "${#ADMINS[@]}" -eq 1 ] || { echo "Dossier d'administration introuvable ou multiple : ${ADMINS[*]:-aucun}"; exit 1; }
ADMIN=${ADMINS[0]}

# Sauvegarde hors de sites-available, puis preparation du nouveau fichier
COPIE=/root/prestashop.conf.$(date +%Y%m%d-%H%M%S)
cp -a "$SITE" "$COPIE"
NOUVEAU=$(mktemp)
awk -v admin="$ADMIN" '
  /# SAE-ADMIN debut/ { saut=1 }
  !saut {
    if ($0 ~ /<VirtualHost[^>]*:443>/) https=1
    if (https && $0 ~ /<\/VirtualHost>/) {
      print "    # SAE-ADMIN debut : administration reservee au reseau ADMIN"
      print "    <Location \"/" admin "\">"
      print "        Require ip 10.10.10.0/24 127.0.0.1"
      print "    </Location>"
      print "    # SAE-ADMIN fin"
      https=0; n++
    }
    print
  }
  /# SAE-ADMIN fin/ { saut=0 }
  END { exit n==1 ? 0 : 1 }
' "$SITE" > "$NOUVEAU" || { echo "Site HTTPS introuvable dans $SITE : rien n'est change"; exit 1; }
cat "$NOUVEAU" > "$SITE"; rm -f "$NOUVEAU"

# Controle de la syntaxe ; en cas d'erreur, on remet l'ancien fichier
if ! apache2ctl configtest; then
  cp -a "$COPIE" "$SITE"; echo "Configuration refusee : ancien fichier remis"; exit 1
fi
systemctl reload apache2
systemctl is-active apache2
diff "$COPIE" "$SITE" || true
echo "OK : /$ADMIN reserve a 10.10.10.0/24. Sauvegarde : $COPIE"
