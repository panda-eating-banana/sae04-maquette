#!/bin/bash
# SAE3.AdminCloud.04 - Etape 14 (sur DB-01, en root) : sonde RPO
# Ecrit une ligne horodatee par minute dans la base odoo. Apres une restauration,
# la derniere ligne retrouvee donne la date des dernieres donnees sauvees (mesure du RPO).
# Retour arriere : systemctl disable --now sonde-rpo.timer ; DROP TABLE public.rpo_probe;
set -euo pipefail
hostname; date
[ "$(hostname -s)" = db-01 ] || { echo "A lancer sur DB-01 uniquement"; exit 1; }
cd /

runuser -u postgres -- psql -v ON_ERROR_STOP=1 -qd odoo <<'SQL'
CREATE TABLE IF NOT EXISTS public.rpo_probe (
    id         bigserial   PRIMARY KEY,
    horodatage timestamptz NOT NULL DEFAULT now()
);
SQL

cat > /etc/systemd/system/sonde-rpo.service <<'EOT'
[Unit]
Description=Sonde RPO : une ligne horodatee dans la base odoo
After=postgresql.service
[Service]
Type=oneshot
WorkingDirectory=/
ExecStart=/usr/sbin/runuser -u postgres -- /usr/bin/psql -v ON_ERROR_STOP=1 -qd odoo -c "insert into public.rpo_probe default values"
EOT

cat > /etc/systemd/system/sonde-rpo.timer <<'EOT'
[Unit]
Description=Sonde RPO toutes les minutes
[Timer]
OnCalendar=*:*:00
AccuracySec=1s
[Install]
WantedBy=timers.target
EOT

systemctl daemon-reload
systemctl enable --now sonde-rpo.timer
echo "Attente de deux mesures..."
sleep 125
runuser -u postgres -- psql -d odoo -c "select id, horodatage from public.rpo_probe order by id desc limit 3"
systemctl list-timers sonde-rpo.timer --no-pager
