# SAE3.AdminCloud.04 - Etape 16 (sur WS2025-HV, PowerShell administrateur) : test T6
# Incident controle sur Odoo, puis restauration chronometree dans le reseau isole vSW-RESTAURATION.
# A lancer phase par phase, dans cet ordre :
#   .\16-test-t6.ps1 -Phase Donnees     commande temoin, attente d'une sauvegarde, commande perdue attendue
#   .\16-test-t6.ps1 -Phase Incident    supprime la commande temoin EN PRODUCTION (confirmation demandee)
#   .\16-test-t6.ps1 -Phase Restaurer   clones DB-R et ERP-R, restauration, mesures RPO et RTO
#   .\16-test-t6.ps1 -Phase Nettoyer    supprime les clones (confirmation demandee)
# Prerequis : etapes 14, 15 et 15b faites, puis export de DB-01 et ERP-01 dans C:\SAE\exports.
param([Parameter(Mandatory)][ValidateSet("Donnees", "Incident", "Restaurer", "Nettoyer")][string]$Phase, [switch]$SansClavier)

# -SansClavier : sans confirmation au clavier ; Restaurer attend alors le fichier C:\SAE\restauration\t6-fin
$ErrorActionPreference = "Stop"
$exports = "C:\SAE\exports"
$racine  = "C:\SAE\restauration"
$preuves = "C:\SAE\captures\t6"
$etatF   = "$racine\t6-etat.json"
$isole   = "vSW-RESTAURATION"
$DB = "sae@10.10.30.11"; $ERP = "sae@10.10.20.12"; $OPS = "sae@10.10.10.20"
$clones = @(
    @{ Nom = "DB-R";  Source = "DB-01";  Hote = "db-01";  Disque = "$racine\transfert-db.vhdx" },
    @{ Nom = "ERP-R"; Source = "ERP-01"; Hote = "erp-01"; Disque = "$racine\transfert-erp.vhdx" }
)
New-Item -ItemType Directory -Force $racine, $preuves | Out-Null
Start-Transcript -Path ("$preuves\{0}-{1:yyyyMMdd-HHmmss}.txt" -f $Phase.ToLower(), (Get-Date)) | Out-Null
Write-Host "$(hostname) | $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss') | phase $Phase"

function Invoke-Distant([string]$Cible, [string]$Script) {
    $f = Join-Path $env:TEMP "t6-distant.sh"
    [IO.File]::WriteAllText($f, ("hostname; date`n" + $Script).Replace("`r", ""))
    scp -q -o BatchMode=yes $f "${Cible}:/tmp/t6-distant.sh"
    if ($LASTEXITCODE -ne 0) { throw "$Cible injoignable" }
    $r = ssh -n -o BatchMode=yes $Cible "sudo -n bash /tmp/t6-distant.sh"
    if ($LASTEXITCODE -ne 0) { $r | Out-Host; throw "echec sur $Cible" }
    $r | Out-Host
    return $r
}
function Invoke-Odoo([string]$Python) {
    $s = "cat > /run/t6.py <<'PY'`n$Python`nPY`ncd /; runuser -u odoo -- odoo shell -c /etc/odoo/odoo.conf -d odoo --no-http --logfile= --log-level=error < /run/t6.py 2>&1 | grep '^T6' || { echo 'pas de reponse Odoo'; exit 1; }"
    return Invoke-Distant $ERP $s
}
function Save-Etat($e) { $e | ConvertTo-Json | Set-Content -Encoding utf8 $etatF }
function Read-Etat { if (-not (Test-Path $etatF)) { throw "phase precedente manquante" }; Get-Content -Raw $etatF | ConvertFrom-Json }
function New-Commande([string]$Ref) {
    Invoke-Odoo @"
p = env['res.partner'].search([('name', '=like', 'CSE Alsace%')], limit=1)
a = env['product.product'].search([('default_code', '=', 'BBF-SABLE')], limit=1)
assert p and a
o = env['sale.order'].create({'partner_id': p.id, 'client_order_ref': '$Ref', 'order_line': [(0, 0, {'product_id': a.id, 'product_uom_qty': 1})]})
env.cr.commit()
print('T6 creee', o.name, o.client_order_ref, o.create_date)
"@ | Out-Null
}
function Get-FinSauvegarde { (ssh -n -o BatchMode=yes $DB "systemctl show sauvegarde-borg.service -p ExecMainExitTimestampMonotonic --value").Trim() }
function Mount-SurOps([string]$Disque, [string]$Script) {
    Add-VMHardDiskDrive -VMName OPS-01 -ControllerType SCSI -Path $Disque
    try {
        Invoke-Distant $OPS ("set -euo pipefail`nfor _ in `$(seq 15); do D=`$(blkid -L transfert || true); [ -n `"`$D`" ] && break; sleep 1; done`n[ -n `"`$D`" ]`nmkdir -p /mnt/transfert; mount `$D /mnt/transfert; trap 'cd /; sync; umount /mnt/transfert' EXIT`n" + $Script)
    } finally {
        Get-VMHardDiskDrive -VMName OPS-01 | Where-Object Path -eq $Disque | Remove-VMHardDiskDrive
    }
}

try {
switch ($Phase) {

"Donnees" {
    $id = Get-Date -Format "yyyyMMdd-HHmmss"
    New-Commande "T6-TEMOIN-$id"
    $avant = Get-FinSauvegarde
    Write-Host "Attente de la prochaine sauvegarde Borg de DB-01 (toutes les 10 minutes)..."
    $limite = (Get-Date).AddMinutes(15)
    do { Start-Sleep 15; $fin = Get-FinSauvegarde } while ($fin -in $avant, "0", "" -and (Get-Date) -lt $limite)
    if ($fin -in $avant, "0", "") { throw "aucune sauvegarde en 15 minutes" }
    Invoke-Distant $DB "systemctl show sauvegarde-borg.service -p Result -p ExecMainExitTimestamp; [ `$(systemctl show sauvegarde-borg.service -p Result --value) = success ]" | Out-Null
    Start-Sleep 65     # au moins une mesure de la sonde apres l'archive
    New-Commande "T6-PERDUE-$id"
    Save-Etat @{ Id = $id; Incident = $null }
    Write-Host "Pret. Lancer la phase Incident tout de suite, avant la sauvegarde suivante."
}

"Incident" {
    $e = Read-Etat
    if (-not $SansClavier -and (Read-Host "Suppression de T6-TEMOIN-$($e.Id) EN PRODUCTION. Taper INCIDENT pour continuer") -cne "INCIDENT") { throw "annule" }
    Invoke-Odoo @"
o = env['sale.order'].search([('client_order_ref', '=', 'T6-TEMOIN-$($e.Id)')])
assert len(o) == 1 and o.state == 'draft'
n = o.name
o.unlink()
env.cr.commit()
print('T6 supprimee', n, 'restantes :', env['sale.order'].search([('client_order_ref', '=like', 'T6-%')]).mapped('client_order_ref'))
"@ | Out-Null
    Save-Etat @{ Id = $e.Id; Incident = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss") }
    Write-Host "Incident enregistre. Lancer la phase Restaurer."
}

"Restaurer" {
    $e = Read-Etat
    if (-not $e.Incident) { throw "phase Incident manquante" }
    $decision = Get-Date
    $libre = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
    if ($libre -lt 4.7) { throw ("RAM libre insuffisante : {0:n1} Go (4,7 Go requis)" -f $libre) }
    if ((Get-VMSwitch $isole).SwitchType -ne "Private") { throw "$isole n'est pas un commutateur prive" }
    $autres = Get-VMNetworkAdapter -All | Where-Object { $_.SwitchName -eq $isole }
    if ($autres) { throw "$isole est deja utilise par : $($autres.VMName -join ', ')" }

    foreach ($c in $clones) {
        if (Get-VM $c.Nom -ErrorAction SilentlyContinue) { throw "$($c.Nom) existe deja : lancer la phase Nettoyer" }
        # Copie du depot Borg hors sauvegarde en cours. AVANT = heure limite des archives acceptees :
        # une sauvegarde faite apres l'incident contiendrait deja les donnees abimees.
        Mount-SurOps $c.Disque @"
for _ in `$(seq 60); do pgrep -u borg -f 'borg serve' >/dev/null || break; sleep 2; done
rm -rf /mnt/transfert/borg /mnt/transfert/*-t6.log /mnt/transfert/AUTORISATION-T6
mkdir -p /mnt/transfert/borg
cp -a /srv/borg/$($c.Hote) /mnt/transfert/borg/
echo '$($e.Incident)' > /mnt/transfert/AVANT
echo $($c.Hote) > /mnt/transfert/AUTORISATION-T6
du -sh /mnt/transfert/borg/*
"@ | Out-Null

        $vmcx = Get-ChildItem "$exports\$($c.Source)\Virtual Machines\*.vmcx" | Select-Object -First 1
        if (-not $vmcx) { throw "export de $($c.Source) introuvable" }
        $dest = "$racine\$($c.Nom)"
        $vm = Import-VM -Path $vmcx.FullName -Copy -GenerateNewId -VirtualMachinePath $dest -VhdDestinationPath "$dest\Disques" -SnapshotFilePath $dest
        Rename-VM -VM $vm -NewName $c.Nom
        if ((Get-VM $c.Nom).State -eq "Saved") { Remove-VMSavedState $c.Nom }
        Set-VM $c.Nom -AutomaticStartAction Nothing -AutomaticCheckpointsEnabled $false
        Get-VMDvdDrive $c.Nom | Set-VMDvdDrive -Path $null
        Get-VMNetworkAdapter $c.Nom | Set-VMNetworkAdapter -DynamicMacAddress
        Get-VMNetworkAdapter $c.Nom | Connect-VMNetworkAdapter -SwitchName $isole
        Add-VMHardDiskDrive -VMName $c.Nom -ControllerType SCSI -Path $c.Disque
        # Controle avant demarrage : aucune carte ailleurs que sur le reseau isole, aucun disque de production
        if (Get-VMNetworkAdapter $c.Nom | Where-Object SwitchName -ne $isole) { throw "$($c.Nom) n'est pas isole" }
        if (Get-VMHardDiskDrive $c.Nom | Where-Object { $_.Path -notlike "$racine\*" }) { throw "$($c.Nom) utilise un disque hors de $racine" }
    }
    foreach ($c in $clones) { Start-VM $c.Nom; Write-Host "$($c.Nom) demarree $(Get-Date -Format HH:mm:ss)" }
    Write-Host "Ouvrir la console des clones (vmconnect localhost ERP-R). Attendre la ligne FIN sur les deux."
    if ($SansClavier) {
        $limite = (Get-Date).AddMinutes(35)
        while (-not (Test-Path "$racine\t6-fin") -and (Get-Date) -lt $limite) { Start-Sleep 2 }
        Remove-Item "$racine\t6-fin" -ErrorAction SilentlyContinue
    } else { Read-Host "Appuyer sur Entree quand les deux clones affichent FIN (ou ECHEC)" | Out-Null }

    $logs = @{}
    foreach ($c in $clones) {
        Stop-VM $c.Nom -Force
        Get-VMHardDiskDrive $c.Nom | Where-Object Path -eq $c.Disque | Remove-VMHardDiskDrive
        $logs[$c.Nom] = Mount-SurOps $c.Disque "cat /mnt/transfert/$($c.Hote)-t6.log; rm -f /mnt/transfert/AUTORISATION-T6"
        $logs[$c.Nom] | Set-Content -Encoding utf8 "$preuves\$($c.Nom)-t6.log"
    }

    $sonde = [regex]::Match(($logs["DB-R"] -join "`n"), "DERNIERE_SONDE=(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)").Groups[1].Value
    $retabli = [regex]::Match(($logs["ERP-R"] -join "`n"), "(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) \| SERVICE_RETABLI").Groups[1].Value
    if (-not $sonde -or -not $retabli) { throw "mesure incomplete : lire les journaux dans $preuves" }
    $rpo = [datetime]$e.Incident - [datetime]$sonde
    $rto = [datetime]$retabli - $decision
    $orm = $logs["ERP-R"] -join "`n"
    $resultat = [ordered]@{
        Incident            = $e.Incident
        DerniereSonde       = $sonde
        RPO                 = $rpo.ToString("hh\:mm\:ss")
        Decision            = $decision.ToString("yyyy-MM-dd HH:mm:ss")
        ServiceRetabli      = $retabli
        RTO                 = $rto.ToString("hh\:mm\:ss")
        TemoinRetrouve      = $orm -match "ORM .*T6-TEMOIN-$($e.Id)"
        PerdueAbsente       = -not ($orm -match "T6-PERDUE-$($e.Id)")
    }
    $resultat | ConvertTo-Json | Set-Content -Encoding utf8 "$preuves\resultat-t6.json"
    [pscustomobject]$resultat | Format-List
    Write-Host "La production n'est pas modifiee par la restauration : la commande temoin n'y est pas remise."
}

"Nettoyer" {
    $presents = Get-VM | Where-Object Name -in "DB-R", "ERP-R"
    foreach ($vm in $presents) {
        if (Get-VMHardDiskDrive $vm.Name | Where-Object { $_.Path -notlike "$racine\$($vm.Name)\*" -and $_.Path -notlike "$racine\transfert-*" }) { throw "$($vm.Name) : disque inattendu, rien n'est supprime" }
    }
    if (-not $SansClavier -and (Read-Host "Suppression des clones DB-R et ERP-R et de leurs disques. Taper SUPPRIMER") -cne "SUPPRIMER") { throw "annule" }
    foreach ($vm in $presents) {
        if ($vm.State -ne "Off") { Stop-VM $vm.Name -TurnOff -Force }
        Remove-VM $vm.Name -Force
    }
    foreach ($n in "DB-R", "ERP-R") { if (Test-Path "$racine\$n") { Remove-Item "$racine\$n" -Recurse -Force } }
    Write-Host "Clones supprimes. Les exports, les disques de transfert et les preuves sont conserves."
}
}
} finally { Stop-Transcript | Out-Null }
