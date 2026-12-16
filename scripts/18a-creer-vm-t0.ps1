# 18a - Cree une VM jetable pour le test T0 et y installe Debian 13.8 sans intervention (fichier de reponses 18a-preseed.cfg).
# Memes reglages que dans le script 05, mais sur vSW-ADMIN et sans demarrage automatique.
#   .\18a-creer-vm-t0.ps1                                          T0-WEB, 10.10.10.21, 2 Go
#   .\18a-creer-vm-t0.ps1 -Nom T0-ERP -Ip 10.10.10.22 -Memoire 3GB
param([string]$Nom = "T0-WEB", [string]$Ip = "10.10.10.21", [int64]$Memoire = 2GB)
$ErrorActionPreference = "Stop"
$iso = "C:\ISO\debian13.iso"; $t = "C:\SAE\outils\t0"; $r = "C:\Hyper-V\$Nom"
if (Get-VM $Nom -ErrorAction SilentlyContinue) { throw "$Nom existe deja" }
if (Test-Connection $Ip -Count 2 -Quiet) { throw "$Ip repond deja" }
$libre = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB
if ($libre - $Memoire / 1GB -lt 2) { throw "pas assez de memoire libre : $libre Go" }

# 1. Fichier de reponses, ajoute a l'initrd de l'installateur
$c = [IO.File]::ReadAllText("$PSScriptRoot\18a-preseed.cfg").Replace("CLE_SSH_PUBLIQUE", (Get-Content "$env:USERPROFILE\.ssh\id_ed25519.pub" -Raw).Trim())
$c = $c -replace '(get_ipaddress string ).*', "`${1}$Ip" -replace '(get_hostname string ).*', "`${1}$($Nom.ToLower())" -replace '= \d+ \]', '= 41943040 ]'
New-Item -ItemType Directory -Force "$t\initrd" | Out-Null
[IO.File]::WriteAllText("$t\initrd\preseed.cfg", $c.Replace("`r", ""), (New-Object Text.UTF8Encoding $false))
Push-Location "$t\initrd"; tar --format=newc -cf ..\pre.cpio preseed.cfg; Pop-Location
$o = [IO.File]::Create("$t\pre.cpio.gz"); $g = New-Object IO.Compression.GZipStream $o, ([IO.Compression.CompressionMode]::Compress)
$b = [IO.File]::ReadAllBytes("$t\pre.cpio"); $g.Write($b, 0, $b.Length); $g.Close(); $o.Close()

# 2. Petit disque de demarrage : chargeur signe, noyau et initrd de l'ISO, plus le fichier de reponses
New-Item -ItemType Directory -Force $r | Out-Null
$l = (Mount-DiskImage $iso -PassThru -Access ReadOnly | Get-Volume).DriveLetter
New-VHD "$r\installeur.vhdx" -SizeBytes 1GB -Dynamic | Out-Null
$d = Mount-VHD "$r\installeur.vhdx" -Passthru | Get-Disk; Initialize-Disk $d.Number -PartitionStyle GPT
$p = New-Partition -DiskNumber $d.Number -UseMaximumSize -AssignDriveLetter; $x = $p.DriveLetter
Format-Volume -Partition $p -FileSystem FAT32 -NewFileSystemLabel T0INST -Confirm:$false | Out-Null
foreach ($k in "EFI", "boot") { robocopy "${l}:\$k" "${x}:\$k" /E /A-:R /NFL /NDL /NJH /NJS | Out-Null }
New-Item -ItemType Directory "${x}:\install.amd", "${x}:\EFI\debian" -Force | Out-Null
[IO.File]::Copy("${l}:\install.amd\vmlinuz", "${x}:\install.amd\vmlinuz")
$o = [IO.File]::Create("${x}:\install.amd\initrd.gz")
foreach ($s in "${l}:\install.amd\initrd.gz", "$t\pre.cpio.gz") { $b = [IO.File]::ReadAllBytes($s); $o.Write($b, 0, $b.Length) }; $o.Close()
$menu = "set timeout=2`nset default=0`nsearch --no-floppy --label T0INST --set=root`nmenuentry 'Installation automatique $Nom' {`n  linux /install.amd/vmlinuz auto=true priority=critical locale=fr_FR.UTF-8 keymap=fr vga=788 --- quiet`n  initrd /install.amd/initrd.gz`n}`n"
foreach ($f in "${x}:\boot\grub\grub.cfg", "${x}:\EFI\debian\grub.cfg") { [IO.File]::WriteAllText($f, $menu) }
Dismount-VHD "$r\installeur.vhdx"; Dismount-DiskImage $iso | Out-Null

# 3. VM
New-VM $Nom -Generation 2 -MemoryStartupBytes $Memoire -Path C:\Hyper-V -NewVHDPath "$r\$Nom.vhdx" -NewVHDSizeBytes 20GB -SwitchName vSW-ADMIN | Out-Null
Set-VMProcessor $Nom -Count 2; Set-VMMemory $Nom -DynamicMemoryEnabled $false
Set-VM $Nom -AutomaticCheckpointsEnabled $false -AutomaticStartAction Nothing -AutomaticStopAction ShutDown -Notes "VM jetable du test T0 (16/12/2026)"
Add-VMHardDiskDrive $Nom -Path "$r\installeur.vhdx"; Add-VMDvdDrive $Nom -Path $iso
Set-VMFirmware $Nom -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority -FirstBootDevice (Get-VMHardDiskDrive $Nom | Where-Object Path -match installeur)
Start-VM $Nom
"DEBUT installation Debian $Nom : $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"

# 4. L'installateur eteint la VM quand il a fini ; on retire alors l'ISO et le disque de demarrage
$fin = (Get-Date).AddMinutes(25)
while ((Get-VM $Nom).State -ne "Off" -and (Get-Date) -lt $fin) { Start-Sleep 5 }
if ((Get-VM $Nom).State -ne "Off") { throw "installation non terminee apres 25 min" }
"FIN installation Debian $Nom : $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
Get-VMHardDiskDrive $Nom | Where-Object Path -match installeur | Remove-VMHardDiskDrive
Set-VMDvdDrive $Nom -Path $null
Set-VMFirmware $Nom -FirstBootDevice (Get-VMHardDiskDrive $Nom)
Start-VM $Nom
