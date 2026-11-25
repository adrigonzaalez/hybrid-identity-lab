#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Creates the virtual network and the two virtual machines of the hybrid identity lab.

.DESCRIPTION
    - An internal virtual switch with NAT, so the VMs reach the internet without
      touching the home network (the lab is isolated, 192.168.100.0/24).
    - DC01: Windows Server, the future domain controller.
    - CL01: Windows 11 Enterprise, the employee workstation.
    The script can be run twice: whatever already exists is skipped.
    It does not start the VMs and does not install anything inside them.

.EXAMPLE
    .\01-create-lab.ps1 -ServerIso "C:\ISO\server.iso" -ClientIso "C:\ISO\win11.iso"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ServerIso,
    [Parameter(Mandatory)][string]$ClientIso,
    [string]$LabPath      = "C:\HyperV\HybridIdentityLab",
    [string]$SwitchName   = "LabSwitch",
    [string]$NatName      = "LabNat",
    [string]$Subnet       = "192.168.100.0/24",
    [string]$HostIp       = "192.168.100.1",
    [int]$PrefixLength    = 24
)

$ErrorActionPreference = "Stop"

# --- Checks before touching anything ---------------------------------------
if (-not (Get-Command Get-VMSwitch -ErrorAction SilentlyContinue)) {
    throw "The Hyper-V PowerShell module is not available. Is Hyper-V enabled and the PC restarted?"
}
foreach ($iso in $ServerIso, $ClientIso) {
    if (-not (Test-Path -LiteralPath $iso)) { throw "ISO not found: $iso" }
}
New-Item -ItemType Directory -Force -Path $LabPath | Out-Null

# --- 1. Virtual network: internal switch + NAT -----------------------------
if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name $SwitchName -SwitchType Internal | Out-Null
    Write-Host "Created virtual switch '$SwitchName'."
}

$hostAdapter = "vEthernet ($SwitchName)"
if (-not (Get-NetIPAddress -InterfaceAlias $hostAdapter -IPAddress $HostIp -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceAlias $hostAdapter -IPAddress $HostIp -PrefixLength $PrefixLength | Out-Null
    Write-Host "Host address $HostIp assigned to '$hostAdapter'."
}

if (-not (Get-NetNat -Name $NatName -ErrorAction SilentlyContinue)) {
    # Windows allows a single NAT network per host. If another one exists, stop and explain.
    $otherNat = Get-NetNat | Where-Object { $_.Name -ne $NatName }
    if ($otherNat) {
        throw "Another NAT network already exists ($($otherNat.Name -join ', ')) and Windows allows only one. Do not delete it blindly: it may belong to Docker or WSL."
    }
    New-NetNat -Name $NatName -InternalIPInterfaceAddressPrefix $Subnet | Out-Null
    Write-Host "Created NAT '$NatName' for $Subnet."
}

# --- 2. Virtual machines ----------------------------------------------------
function New-LabVM {
    param(
        [string]$Name, [string]$Iso, [int]$Cpu, [int]$DiskGB,
        [int64]$MemStartup, [int64]$MemMin, [int64]$MemMax, [switch]$Tpm
    )
    if (Get-VM -Name $Name -ErrorAction SilentlyContinue) {
        Write-Host "VM $Name already exists, skipped."
        return
    }
    $vhd = Join-Path $LabPath "$Name.vhdx"
    New-VM -Name $Name -Generation 2 -MemoryStartupBytes $MemStartup `
           -NewVHDPath $vhd -NewVHDSizeBytes ($DiskGB * 1GB) `
           -SwitchName $SwitchName -Path $LabPath | Out-Null
    Set-VM -Name $Name -ProcessorCount $Cpu `
           -DynamicMemory -MemoryMinimumBytes $MemMin -MemoryMaximumBytes $MemMax `
           -AutomaticCheckpointsEnabled $false
    Add-VMDvdDrive -VMName $Name -Path $Iso
    Set-VMFirmware -VMName $Name -FirstBootDevice (Get-VMDvdDrive -VMName $Name)
    if ($Tpm) {
        # Windows 11 needs a (virtual) TPM
        Set-VMKeyProtector -VMName $Name -NewLocalKeyProtector
        Enable-VMTPM -VMName $Name
    }
    Write-Host "Created VM $Name."
}

New-LabVM -Name "DC01" -Iso $ServerIso -Cpu 2 -DiskGB 60 `
          -MemStartup 3GB -MemMin 2GB -MemMax 4GB

New-LabVM -Name "CL01" -Iso $ClientIso -Cpu 2 -DiskGB 64 `
          -MemStartup 4GB -MemMin 3GB -MemMax 4GB -Tpm

# --- Summary -----------------------------------------------------------------
Write-Host ""
Get-VM -Name DC01, CL01 | Format-Table Name, State, ProcessorCount, MemoryStartup, MemoryMaximum -AutoSize
Write-Host "Lab network: $Subnet (host $HostIp). Next: start DC01 and install Windows Server."
