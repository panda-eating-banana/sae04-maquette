# SAE3.AdminCloud.04 - Maquette Hyper-V
# Etape 02 (sur le PORTABLE) : copier les ISO et les scripts dans la VM WS2025-HV
# A lancer une fois Windows Server installe et demarre, PowerShell en administrateur :
#   powershell -ExecutionPolicy Bypass -File C:\SAE\scripts\02-copier-iso-dans-vm.ps1
# Les fichiers arrivent au meme chemin dans la VM (C:\ISO\..., C:\SAE\scripts\...).

$vm = "WS2025-HV"

# Copy-VMFile a besoin du service d'integration "Interface de services d'invite" (desactive par defaut)
Get-VMIntegrationService -VMName $vm |
    Where-Object { $_.Id -like "*6C09BB55-D683-4DA0-8931-C9BF705F6480" -or $_.Name -match "Guest Service|invit" } |
    Enable-VMIntegrationService
Start-Sleep -Seconds 10

$fichiers = @("C:\ISO\debian13.iso", "C:\ISO\opnsense.iso") + @((Get-ChildItem C:\SAE\scripts\*.ps1).FullName)
foreach ($f in $fichiers) {
    if (-not (Test-Path $f)) { Write-Warning "Introuvable : $f"; continue }
    Write-Host "Copie de $f ..."
    Copy-VMFile -Name $vm -SourcePath $f -DestinationPath $f -CreateFullPath -FileSource Host -Force
}
Write-Host "Termine. Verifie dans la VM : C:\ISO et C:\SAE\scripts"
