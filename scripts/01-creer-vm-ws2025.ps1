# SAE3.AdminCloud.04 - Maquette Hyper-V
# Etape 01 : creation de la VM hote Windows Server 2025 (Hyper-V imbrique)
# A lancer sur le portable, PowerShell en administrateur :
#   powershell -ExecutionPolicy Bypass -File C:\SAE\scripts\01-creer-vm-ws2025.ps1

$vm  = "WS2025-HV"
$iso = "C:\ISO\WS2025.iso"

if (-not (Test-Path $iso)) { throw "ISO introuvable : $iso" }
if (Get-VM -Name $vm -ErrorAction SilentlyContinue) { throw "La VM $vm existe deja" }

# 20 Go RAM fixe, 12 vCPU, disque 180 Go (dynamique), Gen 2
New-VM -Name $vm -Generation 2 -MemoryStartupBytes 20GB `
       -NewVHDPath "C:\Hyper-V\$vm\$vm.vhdx" -NewVHDSizeBytes 180GB `
       -SwitchName "Default Switch"
Set-VMProcessor $vm -Count 12 -ExposeVirtualizationExtensions $true   # virtualisation imbriquee
Set-VMMemory $vm -DynamicMemoryEnabled $false                         # obligatoire pour l'imbrication
Get-VMNetworkAdapter $vm | Set-VMNetworkAdapter -MacAddressSpoofing On # pour que les VM internes sortent sur le reseau
# Arret propre avec le portable : une VM qui heberge Hyper-V ne supporte pas l'enregistrement (save)
Set-VM $vm -AutomaticCheckpointsEnabled $false -AutomaticStopAction ShutDown
Add-VMDvdDrive $vm -Path $iso
Set-VMFirmware $vm -FirstBootDevice (Get-VMDvdDrive $vm)

Start-VM $vm
vmconnect localhost $vm
