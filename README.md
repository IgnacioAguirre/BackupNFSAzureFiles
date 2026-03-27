# BackupNFS - Azure Files NFS Backup Lab

Laboratorio de demostración para respaldar **Azure Files NFS shares** utilizados por sistemas SAP (ASCS/ERS) mediante **Azure Automation Hybrid Runbook Worker** y `rsync`.

## Contexto

Azure Backup **no soporta Azure Files NFS shares** de forma nativa (solo SMB). Este laboratorio implementa una solución alternativa basada en:

- Una **VM Linux** que actúa como Hybrid Runbook Worker
- **rsync** para copias incrementales de los NFS shares a disco local
- **Azure Automation** para programar y orquestar los backups
- **Azure Monitor** para alertas de fallos y ejecuciones perdidas

## Arquitectura

```
Azure Files NFS (Premium)          Linux VM (HRW)              Azure Automation
┌──────────────────────┐     ┌─────────────────────────┐    ┌──────────────────┐
│ sap-ascs (NFS 4.1)   │────>│ /mnt/nfs/sap-ascs       │    │ Runbook          │
│ sap-ers  (NFS 4.1)   │────>│ /mnt/nfs/sap-ers        │<───│ (PowerShell 7.2) │
└──────────────────────┘     │                         │    │                  │
                             │ rsync -avz --delete     │    │ Schedule: 02:00  │
                             │         │               │    │ daily (CET)      │
                             │         v               │    └──────────────────┘
                             │ /mnt/backup/sap-ascs    │
                             │ /mnt/backup/sap-ers     │    Azure Monitor
                             └─────────────────────────┘    ┌──────────────────┐
                                                            │ Alert: Job Failed│
                                                            │ Alert: Job Missed│
                                                            │ → Email notif.   │
                                                            └──────────────────┘
```

## Recursos desplegados

| Recurso | Nombre | Descripción |
|---------|--------|-------------|
| Resource Group | `rg-backupnfs-lab` | Grupo de recursos (Spain Central) |
| VNet | `vnet-backupnfs-lab` | 10.0.0.0/16 con 2 subnets |
| Subnet VM | `snet-vm` | 10.0.1.0/24 + Service Endpoint Microsoft.Storage |
| Subnet Storage | `snet-storage` | 10.0.2.0/24 + Service Endpoint Microsoft.Storage |
| NSG | `nsg-vm-backupnfs` | SSH solo desde tu IP pública |
| Storage Account | Premium FileStorage (LRS) | NFS habilitado, soft delete 14 días |
| NFS Shares | `sap-ascs`, `sap-ers` | 100 GB cada uno, NFS 4.1 |
| Management Lock | CanNotDelete | Protege la Storage Account |
| Linux VM | `vm-backupnfs` | **Ubuntu 22.04 LTS** (Jammy), Standard_B2s |
| Managed Identity | SystemAssigned + UserAssigned | Ambas con rol Automation Contributor |
| Automation Account | `aa-backupnfs-lab` | Básico, con identidad SystemAssigned |
| HRW Group | `hwg-backupnfs` | Grupo del Hybrid Runbook Worker |
| HRW Extension | HybridWorkerForLinux 1.1 | Agente en la VM |
| Runbook | `Backup-NFSFileShares` | PowerShell 7.2, ejecuta rsync |
| Schedule | Diario 02:00 CET | Timezone Europe/Madrid (IANA) |
| Log Analytics | `law-backupnfs-lab` | 30 días retención |
| Monitor Alerts | backup-failed (Sev1), backup-missed (Sev2) | Email al equipo |

## Requisitos previos

- **Terraform** >= 1.5.0
- **Azure CLI** autenticado (`az login`)
- **Provider azurerm** ~> 4.0
- Suscripción Azure con permisos de Contributor

## Despliegue rápido

### 1. Configurar variables

Editar `terraform.tfvars` con tus valores:

```hcl
subscription_id      = "tu-subscription-id"
admin_source_ip      = "tu.ip.publica/32"
admin_ssh_public_key = "ssh-rsa AAAA..."
storage_account_name = "tunombreunico"    # Globalmente único, 3-24 chars alfanuméricos
alert_email          = "tu@email.com"
```

### 2. Generar clave SSH (sin passphrase para el lab)

```powershell
ssh-keygen -t rsa -b 4096 -f "$env:USERPROFILE\.ssh\id_rsa_backupnfs" -N "" -C "backupnfs-lab"
```

Copiar la clave pública al tfvars:

```powershell
Get-Content "$env:USERPROFILE\.ssh\id_rsa_backupnfs.pub"
```

### 3. Desplegar

```bash
terraform init
terraform apply -auto-approve
```

### 4. Conectar a la VM

```bash
ssh -i ~/.ssh/id_rsa_backupnfs azureuser@$(terraform output -raw vm_public_ip)
```

### 5. Verificar NFS mounts

```bash
df -h | grep nfs
ls /mnt/nfs/
```

> **Nota:** Si cloud-init no completó los montajes (la VM fue recreada), montar manualmente:
> ```bash
> sudo mkdir -p /mnt/nfs/sap-ascs /mnt/nfs/sap-ers /mnt/backup
> sudo mount /mnt/nfs/sap-ascs
> sudo mount /mnt/nfs/sap-ers
> ```

## Post-despliegue

1. **Verificar Hybrid Worker** - En el portal de Azure:
   - Automation Account → Hybrid Worker Groups → Verificar que la VM aparece

2. **Test manual del Runbook** - En el portal:
   - Automation Account → Runbooks → Backup-NFSFileShares → Start
   - Seleccionar "Run on: Hybrid Worker" → `hwg-backupnfs`
   - Revisar el output en la pestaña "Output"

## Runbook: backup-nfs.ps1

El runbook PowerShell 7.2 ejecuta en la VM (Hybrid Worker), no en la nube Azure.

### Flujo

1. **Descubre** dinámicamente los shares en `/mnt/nfs/`
2. **Verifica montajes** con `findmnt` — si un share no está montado, lo salta y marca como error (protege el backup existente)
3. **rsync -avz --delete** — copia incremental por cada share
4. **Genera resumen** con tabla de resultados
5. **Lanza excepción** si hay errores → Azure Automation marca el job como Failed → Azure Monitor alerta por email

### Flags rsync

| Flag | Función |
|------|---------|
| `-a` | Modo archivo: preserva permisos, timestamps, symlinks, ownership |
| `-v` | Modo verbose: output detallado para logs |
| `-z` | Compresión durante transferencia |
| `--delete` | Elimina en destino lo que ya no existe en origen (espejo) |

### Protección contra umount accidental

Si un share NFS se desmonta (por error o fallo de red), el runbook **no ejecuta rsync** para ese share. Esto evita que `--delete` borre el backup al sincronizar contra un directorio vacío.

```
[sap-ascs] ERROR - Share is NOT mounted at /mnt/nfs/sap-ascs (skipping to protect backup)
```

## Test de alertas

Para verificar que las alertas funcionan end-to-end:

```bash
# 1. Desmontar un share (simula fallo)
sudo umount /mnt/nfs/sap-ascs

# 2. Ejecutar el runbook manualmente desde Azure Portal
#    → El job debe fallar → Alerta por email

# 3. Restaurar el montaje
sudo mount /mnt/nfs/sap-ascs
df -h | grep nfs
```

## Limpieza

El storage account tiene un management lock. Hay que destruirlo primero:

```bash
terraform destroy -auto-approve -target=azurerm_management_lock.storage
terraform destroy -auto-approve
```

## Estructura de ficheros

```
BackupNFS/
├── main.tf              # Provider azurerm ~> 4.0 y Resource Group
├── network.tf           # VNet, subnets, NSG, service endpoints
├── storage.tf           # Premium FileStorage, NFS shares, lock
├── vm.tf                # Ubuntu 22.04 VM, identidades, roles
├── automation.tf        # Automation Account, HRW, runbook, schedule
├── monitoring.tf        # Log Analytics, alertas (failed/missed)
├── variables.tf         # Variables de entrada
├── outputs.tf           # IPs, endpoints NFS, SSH command
├── terraform.tfvars     # Valores reales (no commitear)
└── scripts/
    ├── cloud-init.yaml  # Provisioning: NFS mounts, PowerShell 7, sample data
    └── backup-nfs.ps1   # Runbook: rsync con mount verification
```

## Decisiones técnicas

| Decisión | Motivo |
|----------|--------|
| **Ubuntu 22.04** (no 24.04) | Python 3.12 en Ubuntu 24.04 eliminó el módulo `imp`, requerido por la extensión HybridWorkerForLinux |
| **rsync** (no Copy-Item) | Copia incremental eficiente, solo transfiere diferencias |
| **SystemAssigned + UserAssigned** identity | La extensión HRW necesita System identity; la User identity se usa para otras operaciones |
| **hybrid_service_url** (no dsc_server_endpoint) | En azurerm ~> 4.0, el endpoint correcto para la extensión HRW es `hybrid_service_url` |
| **Europe/Madrid** timezone | Formato IANA requerido por azurerm ~> 4.0 (no "Romance Standard Time") |
| **findmnt** pre-check | Evita que rsync `--delete` borre backups cuando un share está desmontado |
| **share_properties** (no resource separado) | `azurerm_storage_account_file_service_properties` fue eliminado en azurerm v4 |
| **enabled_metric** (no metric) | Bloque `metric` está deprecated en azurerm v4 |
