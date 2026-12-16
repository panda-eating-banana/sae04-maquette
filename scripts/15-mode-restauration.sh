#!/bin/bash
# SAE3.AdminCloud.04 - Etape 15 (sur DB-01 ET ERP-01, en root) : mode restauration du test T6
# Installe un service qui ne fait RIEN en production. Il ne s'active que dans un clone, si les
# trois conditions sont reunies :
#   1. un disque avec le label "transfert" est branche ;
#   2. ce disque contient le fichier AUTORISATION-T6 avec le nom de la machine ;
#   3. la passerelle FW-01 ne repond pas (reseau isole vSW-RESTAURATION).
# La 3e condition protege la production : le script supprime puis recree la base odoo.
# Retour arriere : systemctl disable mode-restauration ; rm les deux fichiers installes.
set -euo pipefail
hostname; date
case "$(hostname -s)" in db-01|erp-01) ;; *) echo "A lancer sur DB-01 ou ERP-01"; exit 1 ;; esac

cat > /usr/local/sbin/mode-restauration <<'EOT'
#!/bin/bash
set -uo pipefail
H=$(hostname -s)
M=/mnt/transfert
cd /

# 1. Disque de transfert : attente de 30 s au plus, sinon on sort sans rien faire
DISQUE=""
for _ in $(seq 15); do
  udevadm settle --timeout=2 || true
  DISQUE=$(blkid -L transfert || true)
  [ -n "$DISQUE" ] && break
  sleep 2
done
if [ -z "$DISQUE" ]; then echo "Pas de disque transfert : mode normal, rien a faire"; exit 0; fi

mkdir -p "$M"
mountpoint -q "$M" || mount "$DISQUE" "$M" || { echo "Montage impossible"; exit 1; }
LOG="$M/$H-t6.log"
note() { echo "$(date '+%Y-%m-%d %H:%M:%S') | $*" | tee -a "$LOG" /dev/tty1; sync; }
echec() { note "ECHEC : $*"; exit 1; }

# 2. Fichier d'autorisation
if ! grep -qx "$H" "$M/AUTORISATION-T6" 2>/dev/null; then
  echo "Disque transfert sans autorisation pour $H : rien a faire"; umount "$M"; exit 0
fi

# 3. Reseau isole : en production, FW-01 repond toujours aux requetes ARP
IFACE=$(ip -o -4 route show default | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1);exit}}')
PASSERELLE=$(ip -o -4 route show default | awk '{print $3;exit}')
[ -n "$IFACE" ] && [ -n "$PASSERELLE" ] || echec "interface ou passerelle introuvable"
ping -c 3 -W 1 -I "$IFACE" "$PASSERELLE" >/dev/null 2>&1
if ip neigh show "$PASSERELLE" dev "$IFACE" | grep -q lladdr; then
  echec "la passerelle $PASSERELLE repond : on est en production, arret immediat"
fi

note "Debut du mode restauration sur $H (interface $IFACE, passerelle absente)"
systemctl disable --now sauvegarde-borg.timer >/dev/null 2>&1
systemctl stop sauvegarde-borg.service >/dev/null 2>&1
note "Sauvegarde Borg desactivee dans le clone"

export BORG_REPO="$M/borg/$H"
export BORG_PASSCOMMAND="cat /root/.borg-passphrase"
export BORG_RELOCATED_REPO_ACCESS_IS_OK=yes
T=/root/t6
rm -rf "$T"; install -d -m 700 "$T"

derniere_archive() {
  borg break-lock 2>>"$LOG"
  # AVANT = heure de l'incident : les archives plus recentes contiennent deja les donnees abimees
  [ -s "$M/AVANT" ] || return
  borg list --format '{archive}{NL}' 2>>"$LOG" | awk -v h="$H-" -v max="$(cat "$M/AVANT")" 'index($0,h)==1 { if (substr($0,length(h)+1) <= max) a=$0 } END { print a }'
}

case "$H" in
db-01)
  systemctl disable --now sonde-rpo.timer >/dev/null 2>&1
  note "Sonde RPO desactivee dans le clone"
  ip route replace 10.10.20.0/24 dev "$IFACE" && note "Route directe vers 10.10.20.0/24"
  A=$(derniere_archive); [ -n "$A" ] || echec "aucune archive Borg lisible"
  note "Archive choisie : $A"
  (cd "$T" && borg extract "::$A" var/backups/sae/odoo.dump) 2>>"$LOG" || echec "extraction Borg"
  D="$T/odoo.dump"; mv "$T/var/backups/sae/odoo.dump" "$D"
  chown postgres: "$D"; chmod 711 /root "$T"
  note "Dump extrait : $(stat -c %s "$D") octets, sha256 $(sha256sum "$D" | cut -c1-16)"
  for _ in $(seq 60); do runuser -u postgres -- pg_isready -q && break; sleep 1; done
  runuser -u postgres -- dropdb --if-exists --force odoo 2>>"$LOG" || echec "dropdb"
  note "Base odoo du clone supprimee"
  runuser -u postgres -- pg_restore --exit-on-error --create -d postgres "$D" 2>>"$LOG" || echec "pg_restore"
  chmod 700 /root "$T"
  note "Base odoo restauree"
  note "DERNIERE_SONDE=$(runuser -u postgres -- psql -Atd odoo -c 'select max(horodatage) from public.rpo_probe')"
  note "Commandes presentes dans la base restauree :"
  runuser -u postgres -- psql -d odoo -c "select name, state, amount_total, create_date from sale_order order by id" | tee -a "$LOG"
  # Signal pour ERP-R : il ne doit pas demarrer Odoo sur l'ancienne base
  install -d /run/t6; echo "$A" > /run/t6/pret
  systemd-run --quiet --unit=t6-signal /usr/bin/python3 -m http.server 8099 --directory /run/t6
  note "BASE_PRETE"
  ;;
erp-01)
  systemctl stop odoo
  ip route replace 10.10.30.0/24 dev "$IFACE" && note "Route directe vers 10.10.30.0/24"
  if [ -d "$BORG_REPO" ]; then
    A=$(derniere_archive); [ -n "$A" ] || echec "aucune archive Borg lisible"
    note "Archive choisie : $A"
    (cd / && borg extract "::$A" var/lib/odoo) 2>>"$LOG" || echec "extraction Borg"
    note "Fichiers d'Odoo (/var/lib/odoo) restaures"
  fi
  note "Attente du signal de DB-R"
  for _ in $(seq 300); do curl -sf -m 3 http://10.10.30.11:8099/pret -o /run/t6-pret && break; sleep 2; done
  [ -s /run/t6-pret ] || echec "DB-R n'a pas signale la fin de la restauration"
  timeout 5 bash -c '</dev/tcp/10.10.30.11/5432' || echec "PostgreSQL injoignable"
  note "Base prete, archive $(cat /run/t6-pret)"
  systemctl start odoo
  C=000
  for _ in $(seq 150); do C=$(curl -sk -m 10 -o /dev/null -w '%{http_code}' https://127.0.0.1/web/login); [ "$C" = 200 ] && break; sleep 2; done
  [ "$C" = 200 ] || echec "page de connexion Odoo en erreur ($C)"
  note "SERVICE_RETABLI page de connexion HTTP 200"
  note "Commandes lues par Odoo lui-meme (ORM) :"
  echo "for o in env['sale.order'].search([], order='id'): print('ORM', o.name, o.client_order_ref or '-', o.partner_id.name, o.state, o.amount_total)" > /run/t6-orm.py
  timeout 180 runuser -u odoo -- odoo shell -c /etc/odoo/odoo.conf -d odoo --no-http --logfile= --log-level=error < /run/t6-orm.py 2>&1 | grep '^ORM' | tee -a "$LOG"
  ;;
esac
note "FIN"
EOT
chmod 700 /usr/local/sbin/mode-restauration
bash -n /usr/local/sbin/mode-restauration

APRES="local-fs.target network-online.target"
[ "$(hostname -s)" = db-01 ] && APRES="$APRES postgresql.service"
cat > /etc/systemd/system/mode-restauration.service <<EOT
[Unit]
Description=Mode restauration T6 (inactif sans disque transfert autorise)
Wants=network-online.target
After=$APRES
[Service]
Type=oneshot
RemainAfterExit=yes
TimeoutStartSec=1800
ExecStart=/usr/local/sbin/mode-restauration
[Install]
WantedBy=multi-user.target
EOT
systemctl daemon-reload
systemctl enable mode-restauration.service

echo "--- Essai en production : le service doit se terminer sans rien faire"
systemctl restart mode-restauration.service
systemctl show mode-restauration -p Result -p ExecMainStatus -p ActiveState
journalctl -u mode-restauration --since "-2 min" --no-pager -o cat | tail -4
systemctl is-active sauvegarde-borg.timer
ls /mnt/transfert 2>/dev/null && echo "ATTENTION : /mnt/transfert existe" || echo "Aucun montage transfert"
