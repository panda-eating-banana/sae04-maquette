# SAE3.AdminCloud.04 - Maquette Hyper-V
# Etape 04 (dans la VM WS2025-HV) : 5 commutateurs virtuels + IP du poste d'admin
# Prerequis : role Hyper-V installe (etape 03), ISO copiees dans C:\ISO (etape 02).
# A lancer depuis la console Hyper-V (vmconnect) : la VM perd son acces reseau direct, c'est voulu.
#   powershell -ExecutionPolicy Bypass -File C:\SAE\scripts\04-vswitch.ps1

$ErrorActionPreference = "Stop"

# Emplacement par defaut des VM et de leurs disques
New-Item -ItemType Directory -Force -Path C:\Hyper-V | Out-Null
Set-VMHost -VirtualMachinePath C:\Hyper-V -VirtualHardDiskPath C:\Hyper-V

# La carte reseau de la VM (la seule qui n'est pas un vEthernet)
$nic = @(Get-NetAdapter | Where-Object { $_.Name -notlike "vEthernet*" })
if ($nic.Count -ne 1) { throw "Attendu 1 carte reseau, trouve $($nic.Count) : $($nic.Name -join ', ')" }

# vSW-EXT : externe, NON partage avec Windows Server -> tout le trafic passe par FW-01
New-VMSwitch -Name "vSW-EXT" -NetAdapterName $nic[0].Name -AllowManagementOS $false | Out-Null
# vSW-ADMIN : interne, Windows Server y est le poste d'admin (10.10.10.10)
New-VMSwitch -Name "vSW-ADMIN" -SwitchType Internal | Out-Null
# Prives : seules les VM y sont branchees
New-VMSwitch -Name "vSW-SERVICES"     -SwitchType Private | Out-Null
New-VMSwitch -Name "vSW-DONNÉES"      -SwitchType Private | Out-Null
New-VMSwitch -Name "vSW-RESTAURATION" -SwitchType Private | Out-Null

# IP statique du poste d'admin ; passerelle et DNS = FW-01
$adm = Get-NetAdapter -Name "vEthernet (vSW-ADMIN)"
New-NetIPAddress -InterfaceIndex $adm.ifIndex -IPAddress 10.10.10.10 -PrefixLength 24 -DefaultGateway 10.10.10.254 | Out-Null
Set-DnsClientServerAddress -InterfaceIndex $adm.ifIndex -ServerAddresses 10.10.10.254

Get-VMSwitch | Select-Object Name, SwitchType | Format-Table -AutoSize
Get-NetIPAddress -InterfaceIndex $adm.ifIndex -AddressFamily IPv4 | Select-Object InterfaceAlias, IPAddress, PrefixLength
