#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Creates SYNC01, the server that runs Microsoft Entra Connect.
    Entra Connect needs a full GUI and is not supported on Server Core, so it cannot
    run on DC01. Install Windows Server on SYNC01 with the "Desktop Experience" option.
.EXAMPLE
    .\03-create-sync-vm.ps1 -ServerIso "C:\ISO\server.iso"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ServerIso,
    [string]$LabPath    = "C:\HyperV\HybridIdentityLab",
    [string]$SwitchName = "LabSwitch"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $ServerIso)) { throw "ISO not found: $ServerIso" }
if (Get-VM -Name SYNC01 -ErrorAction SilentlyContinue) { Write-Host "VM SYNC01 already exists, skipped."; return }

New-VM -Name SYNC01 -Generation 2 -MemoryStartupBytes 3GB `
       -NewVHDPath (Join-Path $LabPath "SYNC01.vhdx") -NewVHDSizeBytes 60GB `
       -SwitchName $SwitchName -Path $LabPath | Out-Null
Set-VM -Name SYNC01 -ProcessorCount 2 -DynamicMemory -MemoryMinimumBytes 2GB -MemoryMaximumBytes 4GB `
       -AutomaticCheckpointsEnabled $false
Add-VMDvdDrive -VMName SYNC01 -Path $ServerIso
Set-VMFirmware -VMName SYNC01 -FirstBootDevice (Get-VMDvdDrive -VMName SYNC01)
# Look the service up by Id: its name is translated on non-English Windows
Get-VMIntegrationService -VMName SYNC01 |
    Where-Object { $_.Id -like "*6C09BB55-D683-4DA0-8931-C9BF705F6480" } | Enable-VMIntegrationService

Write-Host "Created SYNC01. Install Windows Server with the 'Desktop Experience' option."
