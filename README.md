# Hybrid Identity Lab

[Español](README.es.md)

A small Active Directory domain running on Hyper-V, synchronized with Microsoft Entra ID, with Azure roles assigned to the synchronized groups through Terraform. It models a fictional company of 12 employees in four departments. Everything runs at no cost: Hyper-V ships with Windows Pro, the Windows images are evaluation versions, and the only things created in Azure are a resource group and role assignments, which are free.

This is a learning lab, not a production design. The differences are listed under limitations.

## What it covers

- Hyper-V with an isolated virtual network and NAT, created by script.
- Active Directory Domain Services, DNS and DHCP on Windows Server.
- Organizational units, groups and users built from a CSV with PowerShell, plus a password policy and two group policies.
- A Windows 11 workstation joined to the domain, receiving the policies.
- Synchronization with Microsoft Entra ID (Entra Connect, password hash sync) and sign-in to the cloud with an on-premises account.
- Azure RBAC assigned to synchronized groups with Terraform.

```mermaid
flowchart LR
    subgraph Host["Windows 11 Pro host with Hyper-V"]
        SW["Internal switch + NAT 192.168.100.0/24"]
        DC["DC01 - Windows Server Core<br/>AD DS, DNS, DHCP"]
        SY["SYNC01 - Windows Server<br/>Entra Connect"]
        CL["CL01 - Windows 11 Enterprise"]
        DC --- SW
        SY --- SW
        CL --- SW
    end
    SY -- password hash sync --> EID["Microsoft Entra ID Free"]
    EID -- groups --> TF["Terraform"]
    TF --> RG["Azure resource group<br/>Reader and Contributor roles"]
```

## Repository layout

```
scripts/01-create-lab.ps1     network and virtual machines (run on the host)
scripts/02-populate-ad.ps1    OUs, groups, users, password policy, GPOs (run on DC01)
scripts/03-create-sync-vm.ps1 second server for Entra Connect (run on the host)
scripts/users.csv             the 12 fictional employees
scripts/04-set-upn-suffix.ps1 alternate UPN suffix for the sync (run on DC01)
terraform/main.tf             Azure roles for the synchronized groups
docs/img/                     screenshots
```

## How to reproduce it

1. Enable Hyper-V and download the evaluation ISOs (Windows Server and Windows 11 Enterprise) from the Microsoft Evaluation Center.
2. On the host: `01-create-lab.ps1 -ServerIso <path> -ClientIso <path>`.
3. Install Windows Server (Server Core is enough) on DC01, give it the static address 192.168.100.10, then install AD DS with DNS (domain `corp.local`) and DHCP.
4. On DC01: `02-populate-ad.ps1`. It asks for a lab-only password for the users.
5. Install Windows 11 on CL01 and join it with `Add-Computer -DomainName corp.local`.
6. In the Entra admin center, create an administrator for the sync. On DC01 run `04-set-upn-suffix.ps1 -Suffix <tenant>.onmicrosoft.com`. Create a second server with `03-create-sync-vm.ps1` (Windows Server with Desktop Experience), join it to the domain and install Entra Connect on it with the express settings.
7. In `terraform/`: `terraform init` and `terraform apply`.

## Screenshots

Organizational units and users, seen from Active Directory Users and Computers:

![Organizational units and users](docs/img/01-ou-tree.png)

The two group policies linked to the Computers OU:

![Group policies](docs/img/02-gpo.png)

A domain user signed in on the workstation, with the policy value applied to the machine:

![Workstation signed in as a domain user](docs/img/03-client-policy.png)

The same users in Microsoft Entra ID, synchronized from the local directory:

![Synchronized users in Entra ID](docs/img/04-entra-users.png)

Azure roles assigned to the synchronized groups by Terraform:

![Role assignments on the resource group](docs/img/05-azure-roles.png)

## Decisions and limitations

- **One domain controller.** Fine for a lab. In production there are at least two.
- **Entra Connect runs on its own server.** It needs a full GUI and is not supported on Server Core, and DC01 is Server Core.
- **The domain is `corp.local`, which is not routable.** Entra ID does not accept those user names, so the users get an alternate UPN suffix with the tenant's initial domain.
- **All the fictional users share one lab password.** Never reuse it anywhere else.
- **Evaluation licenses expire** (180 days for the server, 90 for the client).
- **No MFA or conditional access.** Those need paid Entra ID plans.

## Problems I ran into

- Hyper-V integration services have localized names, so `Enable-VMIntegrationService -Name` failed on a Spanish Windows. Looking them up by Id works in any language.
- `$PSScriptRoot` is empty inside a `param` block in Windows PowerShell 5.1, which broke a default value that worked in PowerShell 7.
- A Spanish Windows names the built-in administrator `Administrador`, so `CORP\Administrator` was rejected with a generic wrong user or password error.
- Hyper-V's enhanced session uses Remote Desktop, which standard domain users are not allowed to use, so signing in as a domain user failed until the session type was changed.
- Entra Connect cannot be installed on Server Core, so the sync moved to a second server with Desktop Experience.
