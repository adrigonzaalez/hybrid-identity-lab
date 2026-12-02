#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Makes the lab users syncable with Microsoft Entra ID.
    "corp.local" is not a routable domain, so Entra ID would not accept the user names.
    This adds the tenant's initial domain (<tenant>.onmicrosoft.com) as an alternate UPN
    suffix and moves the users of OU=Corp to it. Run it inside DC01 before the first sync.
.EXAMPLE
    .\04-set-upn-suffix.ps1 -Suffix "contoso123.onmicrosoft.com"
#>
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-z0-9-]+\.onmicrosoft\.com$')][string]$Suffix)

$ErrorActionPreference = "Stop"
Import-Module ActiveDirectory

$root = "OU=Corp,$((Get-ADDomain).DistinguishedName)"
if ((Get-ADForest).UPNSuffixes -notcontains $Suffix) {
    Set-ADForest -Identity (Get-ADForest) -UPNSuffixes @{ Add = $Suffix }
    Write-Host "UPN suffix added: $Suffix"
}
Get-ADUser -Filter * -SearchBase $root | ForEach-Object {
    Set-ADUser -Identity $_ -UserPrincipalName "$($_.SamAccountName)@$Suffix"
}
Get-ADUser -Filter * -SearchBase $root -Properties UserPrincipalName |
    Select-Object Name, UserPrincipalName | Format-Table -AutoSize
