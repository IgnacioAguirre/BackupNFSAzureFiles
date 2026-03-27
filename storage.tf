# -----------------------------------------------------------------------------
# Storage Account (Premium FileStorage) + NFS File Shares
# NFS requires Premium FileStorage kind with LargeFileSharesEnabled
# -----------------------------------------------------------------------------

resource "azurerm_storage_account" "nfs" {
  name                     = var.storage_account_name
  location                 = azurerm_resource_group.this.location
  resource_group_name      = azurerm_resource_group.this.name
  account_tier             = "Premium"
  account_kind             = "FileStorage"
  account_replication_type = "LRS"

  # NFS requires these settings
  https_traffic_only_enabled = false
  min_tls_version            = "TLS1_2"

  network_rules {
    default_action             = "Deny"
    virtual_network_subnet_ids = [azurerm_subnet.storage.id, azurerm_subnet.vm.id]
  }

  share_properties {
    retention_policy {
      days = 14
    }
  }

  tags = var.tags
}

# Simulate SAP NFS shares (ASCS/ERS for different systems)
resource "azurerm_storage_share" "nfs_shares" {
  for_each = toset(var.nfs_share_names)

  name               = each.key
  storage_account_id = azurerm_storage_account.nfs.id
  quota              = var.nfs_share_quota_gb
  enabled_protocol   = "NFS"
  access_tier        = "Premium"
}

# CanNotDelete lock on the storage account
resource "azurerm_management_lock" "storage" {
  name       = "lock-storage-nodelete"
  scope      = azurerm_storage_account.nfs.id
  lock_level = "CanNotDelete"
  notes      = "Prevent accidental deletion of NFS storage for SAP"
}
