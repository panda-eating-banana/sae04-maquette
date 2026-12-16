# SAE3.AdminCloud.04 - Maquette Hyper-V
# Etape 05 (dans la VM WS2025-HV) : creation des 5 VM, generation 2, memoire FIXE
# Prerequis : etape 04 faite, C:\ISO\debian13.iso et C:\ISO\opnsense.iso presents.
#   powershell -ExecutionPolicy Bypass -File C:\SAE\scripts\05-creer-vm.ps1

$ErrorActionPreference = "Stop"
$debian   = "C:\ISO\debian13.iso"
$opnsense = "C:\ISO\opnsense.iso"
$racine   = "C:\Hyper-V"
foreach ($iso in $debian, $opnsense) { if (-not (Test-Path $iso)) { throw "ISO introuvable : $iso" } }

# Data = disque de donnees separe (0 = aucun). Delai = demarrage auto apres FW-01 et DB-01.
$vms = @(
    @{ Nom="FW-01";  CPU=1; RAM=2GB; Sys=8GB;  Data=0;    Switch="vSW-EXT";      Iso=$opnsense; Delai=0  },
    @{ Nom="DB-01";  CPU=2; RAM=2GB; Sys=16GB; Data=20GB; Switch="vSW-DONNÉES";  Iso=$debian;   Delai=30 },
    @{ Nom="OPS-01"; CPU=1; RAM=1GB; Sys=16GB; Data=40GB; Switch="vSW-ADMIN";    Iso=$debian;   Delai=30 },
    @{ Nom="WEB-01"; CPU=2; RAM=2GB; Sys=20GB; Data=0;    Switch="vSW-SERVICES"; Iso=$debian;   Delai=60 },
    @{ Nom="ERP-01"; CPU=2; RAM=2GB; Sys=20GB; Data=0;    Switch="vSW-SERVICES"; Iso=$debian;   Delai=60 }
)

foreach ($v in $vms) {
    $n = $v.Nom
    if (Get-VM -Name $n -ErrorAction SilentlyContinue) { Write-Warning "$n existe deja, ignoree"; continue }

    New-VM -Name $n -Generation 2 -MemoryStartupBytes $v.RAM -Path $racine `
           -NewVHDPath "$racine\$n\$n.vhdx" -NewVHDSizeBytes $v.Sys -SwitchName $v.Switch | Out-Null
    Set-VMProcessor $n -Count $v.CPU
    Set-VMMemory    $n -DynamicMemoryEnabled $false
    # Pas de checkpoint automatique ; redemarrage auto avec l'hote (socle : "fonctionnels apres redemarrage")
    Set-VM $n -AutomaticCheckpointsEnabled $false -AutomaticStartAction Start `
              -AutomaticStartDelay $v.Delai -AutomaticStopAction ShutDown

    if ($v.Data -gt 0) {
        New-VHD -Path "$racine\$n\$n-data.vhdx" -SizeBytes $v.Data -Dynamic | Out-Null
        Add-VMHardDiskDrive $n -Path "$racine\$n\$n-data.vhdx"
    }
    Add-VMDvdDrive $n -Path $v.Iso

    if ($n -eq "FW-01") {
        Set-VMFirmware $n -EnableSecureBoot Off      # OPNsense (FreeBSD) ne gere pas le Secure Boot
    } else {
        Set-VMFirmware $n -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority
    }
    # Disque systeme puis DVD : disque vide au 1er demarrage -> l'installeur se lance,
    # puis la VM demarre sur le disque une fois installee (pas de boucle sur l'ISO)
    $hdd = Get-VMHardDiskDrive $n | Where-Object ControllerLocation -eq 0
    Set-VMFirmware $n -BootOrder $hdd, (Get-VMDvdDrive $n)
    Write-Host "$n creee"
}

# FW-01 : 4 cartes avec MAC fixes pour les reconnaitre dans OPNsense (fin de MAC = reseau)
if (-not (Get-VMNetworkAdapter -VMName FW-01 | Where-Object Name -eq "ADMIN")) {
    Get-VMNetworkAdapter -VMName FW-01 | Rename-VMNetworkAdapter -NewName "EXT"
    Set-VMNetworkAdapter -VMName FW-01 -Name "EXT" -StaticMacAddress "00155D0A0001"
    Add-VMNetworkAdapter -VMName FW-01 -Name "ADMIN"    -SwitchName "vSW-ADMIN"    -StaticMacAddress "00155D0A0010"
    Add-VMNetworkAdapter -VMName FW-01 -Name "SERVICES" -SwitchName "vSW-SERVICES" -StaticMacAddress "00155D0A0020"
    Add-VMNetworkAdapter -VMName FW-01 -Name "DONNEES"  -SwitchName "vSW-DONNÉES"  -StaticMacAddress "00155D0A0030"
}

# Recapitulatif (utile pour le tableau des VM du dossier technique)
Get-VM | Select-Object Name, ProcessorCount, @{n="RAM (Go)";e={$_.MemoryStartup/1GB}}, DynamicMemoryEnabled | Format-Table -AutoSize
Get-VMNetworkAdapter -VMName FW-01 | Select-Object Name, SwitchName, MacAddress | Format-Table -AutoSize
# Si une VM Debian refuse de demarrer l'ISO (erreur Secure Boot) :
#   Set-VMFirmware <VM> -EnableSecureBoot Off
