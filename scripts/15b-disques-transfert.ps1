# SAE3.AdminCloud.04 - Etape 15b (sur WS2025-HV) : creation des 2 disques de transfert du test T6
# Les clones sont isoles et ne voient pas OPS-01 : le depot Borg leur est apporte par ces disques.
# Chaque disque est branche a chaud sur OPS-01, formate en ext4 (label "transfert"), puis debranche.
# Retour arriere : supprimer les deux fichiers .vhdx.
$ErrorActionPreference = "Stop"
$dossier = "C:\SAE\restauration"
$ops = "sae@10.10.10.20"
New-Item -ItemType Directory -Force $dossier | Out-Null

# Formate uniquement un disque entier, de la taille attendue, sans partition ni systeme de fichiers
$sh = @'
#!/bin/bash
set -euo pipefail
hostname; date
ATTENDU=$1
CIBLE=""
for _ in $(seq 10); do
  for d in $(lsblk -dnro NAME,TYPE | awk '$2=="disk"{print $1}'); do
    [ "$(lsblk -bdnro SIZE /dev/$d)" = "$ATTENDU" ] || continue
    [ "$(lsblk -nro NAME /dev/$d | wc -l)" = 1 ] || continue
    [ -z "$(blkid -p -o value -s TYPE /dev/$d || true)" ] || continue
    CIBLE="$CIBLE /dev/$d"
  done
  [ -n "$CIBLE" ] && break
  sleep 1
done
[ "$(echo $CIBLE | wc -w)" = 1 ] || { echo "Disque vierge introuvable ou ambigu : '$CIBLE'"; exit 1; }
mkfs.ext4 -q -L transfert $CIBLE
sync; blkid $CIBLE
'@
$tmp = Join-Path $env:TEMP "t6-formater.sh"
[IO.File]::WriteAllText($tmp, $sh.Replace("`r", ""))
scp -q -o BatchMode=yes $tmp "${ops}:/tmp/t6-formater.sh"
if ($LASTEXITCODE -ne 0) { throw "OPS-01 injoignable" }

foreach ($d in @{ Nom = "transfert-db.vhdx"; Taille = 10GB }, @{ Nom = "transfert-erp.vhdx"; Taille = 1GB }) {
    $chemin = Join-Path $dossier $d.Nom
    if (Test-Path $chemin) { Write-Warning "$chemin existe deja, ignore"; continue }
    New-VHD -Path $chemin -SizeBytes $d.Taille -Dynamic | Out-Null
    Add-VMHardDiskDrive -VMName OPS-01 -ControllerType SCSI -Path $chemin
    try {
        ssh -n -o BatchMode=yes $ops "sudo -n bash /tmp/t6-formater.sh $($d.Taille)"
        if ($LASTEXITCODE -ne 0) { throw "formatage de $($d.Nom) en echec" }
    } finally {
        Get-VMHardDiskDrive -VMName OPS-01 | Where-Object Path -eq $chemin | Remove-VMHardDiskDrive
    }
    Write-Host "$($d.Nom) pret"
}
