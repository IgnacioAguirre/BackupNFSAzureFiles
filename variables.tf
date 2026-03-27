# -----------------------------------------------------------------------------
# Input variables
# -----------------------------------------------------------------------------

variable "subscription_id" {
  description = "Azure Subscription ID"
  type        = string
}

variable "resource_group_name" {
  description = "Name of the resource group"
  type        = string
  default     = "rg-backupnfs-lab"
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "westeurope"
}

variable "project_name" {
  description = "Short name used as prefix for all resources"
  type        = string
  default     = "backupnfs"
}

variable "environment" {
  description = "Environment label (lab, dev, prod)"
  type        = string
  default     = "lab"
}

variable "tags" {
  description = "Tags applied to all resources"
  type        = map(string)
  default = {
    project     = "BackupNFS-Lab"
    environment = "lab"
    purpose     = "SAP NFS Backup Demo"
  }
}

# --- Network ---

variable "admin_source_ip" {
  description = "Your public IP for SSH access (e.g. 203.0.113.10/32)"
  type        = string
}

# --- VM ---

variable "vm_size" {
  description = "VM SKU size"
  type        = string
  default     = "Standard_B2s"
}

variable "admin_username" {
  description = "SSH admin username"
  type        = string
  default     = "azureuser"
}

variable "admin_ssh_public_key" {
  description = "SSH public key for the admin user"
  type        = string
}

# --- Storage / NFS ---

variable "storage_account_name" {
  description = "Globally unique name for the Premium FileStorage account (3-24 lowercase alphanum)"
  type        = string
}

variable "nfs_share_names" {
  description = "List of NFS file share names to create (simulating SAP shares)"
  type        = list(string)
  default = [
    "sap-ascs",
    "sap-ers"
  ]
}

variable "nfs_share_quota_gb" {
  description = "Provisioned quota per NFS share in GB (minimum 100 for Premium)"
  type        = number
  default     = 100
}

# --- Monitoring ---

variable "alert_email" {
  description = "Email address for backup failure alerts"
  type        = string
}
