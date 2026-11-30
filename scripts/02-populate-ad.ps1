#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Builds the fictional company in Active Directory: OUs, groups, users from a CSV,
    password policy and two GPOs. Run it inside DC01. It can be run twice: whatever
    already exists is skipped.
#>
[CmdletBinding()]
param([string]$CsvPath)
# $PSScriptRoot is empty inside the param block in Windows PowerShell 5.1, so the default goes here
if (-not $CsvPath) { $CsvPath = Join-Path $PSScriptRoot "users.csv" }

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory, GroupPolicy

$domain = Get-ADDomain
$dn     = $domain.DistinguishedName
$root   = "OU=Corp,$dn"

function Ensure-OU([string]$Name, [string]$ParentDn) {
    $ouDn = "OU=$Name,$ParentDn"
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$ouDn'" -ErrorAction SilentlyContinue)) {
        New-ADOrganizationalUnit -Name $Name -Path $ParentDn -ProtectedFromAccidentalDeletion $true
        Write-Host "OU created: $ouDn"
    }
    return $ouDn
}

function Ensure-Group([string]$Name, [string]$OuDn, [string]$Description) {
    if (-not (Get-ADGroup -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue)) {
        New-ADGroup -Name $Name -SamAccountName $Name -GroupScope Global -GroupCategory Security `
                    -Path $OuDn -Description $Description
        Write-Host "Group created: $Name"
    }
}

function ConvertTo-Ascii([string]$Text) {
    return ($Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '')
}

function Ensure-Gpo([string]$Name, [string]$TargetDn, [string]$Key, [string]$ValueName, [int]$Value) {
    if (-not (Get-GPO -Name $Name -ErrorAction SilentlyContinue)) {
        $null = New-GPO -Name $Name
        Write-Host "GPO created: $Name"
    }
    $null = Set-GPRegistryValue -Name $Name -Key $Key -ValueName $ValueName -Type DWord -Value $Value
    $linked = (Get-GPInheritance -Target $TargetDn).GpoLinks | Where-Object { $_.DisplayName -eq $Name }
    if (-not $linked) {
        $null = New-GPLink -Name $Name -Target $TargetDn
        Write-Host "GPO linked: $Name -> $TargetDn"
    }
}

# --- 1. Organizational units ----------------------------------------------------------
$null          = Ensure-OU "Corp" $dn
$departmentsOu = Ensure-OU "Departments" $root
$groupsOu      = Ensure-OU "Groups" $root
$computersOu   = Ensure-OU "Computers" $root

# New computers joining the domain land in OU=Computers (where the GPOs apply)
$null = redircmp $computersOu

# --- 2. Domain password policy -----------------------------------------------------------
Set-ADDefaultDomainPasswordPolicy -Identity $domain.DNSRoot -MinPasswordLength 12 -ComplexityEnabled $true `
    -LockoutThreshold 5 -LockoutObservationWindow "00:15:00" -LockoutDuration "00:15:00"

# --- 3. Groups and users from the CSV -------------------------------------------------------
$users = Import-Csv -Path $CsvPath -Encoding UTF8

foreach ($department in ($users.Department | Sort-Object -Unique)) {
    $null = Ensure-OU $department $departmentsOu
    Ensure-Group "GG-$department" $groupsOu "All members of $department"
}
# Groups the final step of the project will use to assign Azure roles
Ensure-Group "GG-Azure-Reader"      $groupsOu "Will receive the Azure Reader role"
Ensure-Group "GG-Azure-Contributor" $groupsOu "Will receive the Azure Contributor role"

$password = Read-Host -AsSecureString "Initial password for the lab users (12+ characters, complex)"

foreach ($u in $users) {
    $sam = (ConvertTo-Ascii ($u.GivenName.Substring(0, 1) + $u.Surname)).ToLower() -replace '[^a-z0-9]', ''
    if (Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue) {
        Write-Host "User already exists: $sam"
        continue
    }
    New-ADUser -Name "$($u.GivenName) $($u.Surname)" -GivenName $u.GivenName -Surname $u.Surname `
        -DisplayName "$($u.GivenName) $($u.Surname)" -SamAccountName $sam `
        -UserPrincipalName "$sam@$($domain.DNSRoot)" -Path "OU=$($u.Department),$departmentsOu" `
        -Department $u.Department -Title $u.Title -AccountPassword $password `
        -Enabled $true -ChangePasswordAtLogon $false
    Add-ADGroupMember -Identity "GG-$($u.Department)" -Members $sam
    if ($u.AzureRole) { Add-ADGroupMember -Identity "GG-Azure-$($u.AzureRole)" -Members $sam }
    Write-Host "User created: $sam ($($u.Department))"
}

# --- 4. Group policies for the workstations -----------------------------------------------------
Ensure-Gpo "GPO-Workstation-Lock-Screen" $computersOu `
    "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" "InactivityTimeoutSecs" 600
Ensure-Gpo "GPO-Block-USB-Storage" $computersOu `
    "HKLM\SYSTEM\CurrentControlSet\Services\USBSTOR" "Start" 4

Write-Host ""
Write-Host "Done. Users in OU=Corp: $((Get-ADUser -Filter * -SearchBase $root).Count)"
