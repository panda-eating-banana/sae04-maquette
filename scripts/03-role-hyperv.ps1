# SAE3.AdminCloud.04 - Maquette Hyper-V
# Etape 03 (dans la VM WS2025-HV) : installer le role Hyper-V. La VM redemarre toute seule.
#   powershell -ExecutionPolicy Bypass -File C:\SAE\scripts\03-role-hyperv.ps1

Install-WindowsFeature -Name Hyper-V -IncludeManagementTools -Restart
