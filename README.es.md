# Hybrid Identity Lab

[English](README.md)

Un pequeño dominio de Active Directory sobre Hyper-V, sincronizado con Microsoft Entra ID, con roles de Azure asignados a los grupos sincronizados mediante Terraform. Simula una empresa ficticia de 12 empleados en cuatro departamentos. Todo funciona sin coste: Hyper-V viene con Windows Pro, las imágenes de Windows son de evaluación, y lo único que se crea en Azure es un grupo de recursos y asignaciones de roles, que son gratuitos.

Es un laboratorio de aprendizaje, no un diseño de producción. Las diferencias están en el apartado de limitaciones.

## Qué cubre

- Hyper-V con una red virtual aislada y NAT, creada con un script.
- Active Directory Domain Services, DNS y DHCP en Windows Server.
- Unidades organizativas, grupos y usuarios creados desde un CSV con PowerShell, más una política de contraseñas y dos directivas de grupo.
- Un puesto de trabajo con Windows 11 unido al dominio, que recibe las directivas.
- Sincronización con Microsoft Entra ID (Entra Connect, sincronización de hash de contraseñas) e inicio de sesión en la nube con una cuenta local.
- Azure RBAC asignado a grupos sincronizados con Terraform.

```mermaid
flowchart LR
    subgraph Host["Equipo Windows 11 Pro con Hyper-V"]
        SW["Switch interno + NAT 192.168.100.0/24"]
        DC["DC01 - Windows Server Core<br/>AD DS, DNS, DHCP"]
        SY["SYNC01 - Windows Server<br/>Entra Connect"]
        CL["CL01 - Windows 11 Enterprise"]
        DC --- SW
        SY --- SW
        CL --- SW
    end
    SY -- sincronizacion de hash --> EID["Microsoft Entra ID Free"]
    EID -- grupos --> TF["Terraform"]
    TF --> RG["Grupo de recursos de Azure<br/>roles Reader y Contributor"]
```

## Estructura del repositorio

```
scripts/01-create-lab.ps1     red y máquinas virtuales (se ejecuta en el host)
scripts/02-populate-ad.ps1    OUs, grupos, usuarios, política de contraseñas, GPOs (en DC01)
scripts/03-create-sync-vm.ps1 segundo servidor para Entra Connect (se ejecuta en el host)
scripts/users.csv             los 12 empleados ficticios
scripts/04-set-upn-suffix.ps1 sufijo UPN alternativo para la sincronización (en DC01)
terraform/main.tf             roles de Azure para los grupos sincronizados
docs/img/                     capturas de pantalla
```

## Cómo reproducirlo

1. Activa Hyper-V y descarga las ISO de evaluación (Windows Server y Windows 11 Enterprise) del Microsoft Evaluation Center.
2. En el host: `01-create-lab.ps1 -ServerIso <ruta> -ClientIso <ruta>`.
3. Instala Windows Server en DC01 (basta Server Core), dale la dirección fija 192.168.100.10 e instala AD DS con DNS (dominio `corp.local`) y DHCP.
4. En DC01: `02-populate-ad.ps1`. Pide una contraseña, solo para el laboratorio, para los usuarios.
5. Instala Windows 11 en CL01 y únelo con `Add-Computer -DomainName corp.local`.
6. En el centro de administración de Entra, crea un administrador para la sincronización. En DC01 ejecuta `04-set-upn-suffix.ps1 -Suffix <tenant>.onmicrosoft.com`. Crea un segundo servidor con `03-create-sync-vm.ps1` (Windows Server con experiencia de escritorio), únelo al dominio e instala en él Entra Connect con la configuración rápida.
7. En `terraform/`: `terraform init` y `terraform apply`.

## Capturas

Unidades organizativas y usuarios, vistos desde Usuarios y equipos de Active Directory:

![Unidades organizativas y usuarios](docs/img/01-ou-tree.png)

Las dos directivas de grupo enlazadas a la unidad Computers:

![Directivas de grupo](docs/img/02-gpo.png)

Un usuario del dominio con sesión iniciada en el puesto de trabajo, con el valor de la directiva aplicado al equipo:

![Puesto de trabajo con un usuario del dominio](docs/img/03-client-policy.png)

Los mismos usuarios en Microsoft Entra ID, sincronizados desde el directorio local:

![Usuarios sincronizados en Entra ID](docs/img/04-entra-users.png)

Roles de Azure asignados a los grupos sincronizados con Terraform:

![Asignaciones de roles en el grupo de recursos](docs/img/05-azure-roles.png)

## Decisiones y limitaciones

- **Un solo controlador de dominio.** Vale para un laboratorio. En producción hay al menos dos.
- **Entra Connect va en su propio servidor.** Necesita una interfaz gráfica completa y no se admite en Server Core, y DC01 es Server Core.
- **El dominio es `corp.local`, que no es enrutable.** Entra ID no acepta esos nombres de usuario, así que los usuarios reciben un sufijo UPN alternativo con el dominio inicial del tenant.
- **Todos los usuarios ficticios comparten una contraseña de laboratorio.** No la reutilices en ningún otro sitio.
- **Las licencias de evaluación caducan** (180 días el servidor, 90 el cliente).
- **Sin MFA ni acceso condicional.** Requieren planes de pago de Entra ID.

## Problemas que me encontré

- Los componentes de integración de Hyper-V tienen el nombre traducido, así que `Enable-VMIntegrationService -Name` falló en un Windows en español. Buscarlos por su Id funciona en cualquier idioma.
- `$PSScriptRoot` está vacío dentro de un bloque `param` en Windows PowerShell 5.1, y eso rompió un valor por defecto que funcionaba en PowerShell 7.
- Un Windows en español llama `Administrador` a la cuenta de administrador integrada, así que `CORP\Administrator` se rechazó con un error genérico de usuario o contraseña incorrectos.
- La sesión mejorada de Hyper-V usa Escritorio remoto, que los usuarios normales del dominio no tienen permitido, así que iniciar sesión como usuario del dominio falló hasta cambiar el tipo de sesión.
- Entra Connect no se puede instalar en Server Core, así que la sincronización pasó a un segundo servidor con experiencia de escritorio.
