# -----------------------------------------------------------------------------
# Azure Automation Account + Hybrid Worker Group + Runbook + Schedule
# -----------------------------------------------------------------------------

resource "azurerm_log_analytics_workspace" "this" {
  name                = "law-${var.project_name}-${var.environment}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = var.tags
}

resource "azurerm_automation_account" "this" {
  name                = "aa-${var.project_name}-${var.environment}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  sku_name            = "Basic"
  tags                = var.tags

  identity {
    type = "SystemAssigned"
  }
}

# Link Automation Account to Log Analytics for job logs
resource "azurerm_log_analytics_linked_service" "automation" {
  resource_group_name = azurerm_resource_group.this.name
  workspace_id        = azurerm_log_analytics_workspace.this.id
  read_access_id      = azurerm_automation_account.this.id
}

# Diagnostic settings to send Automation logs to Log Analytics
resource "azurerm_monitor_diagnostic_setting" "automation" {
  name                       = "diag-automation-to-law"
  target_resource_id         = azurerm_automation_account.this.id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  enabled_log {
    category = "JobLogs"
  }

  enabled_log {
    category = "JobStreams"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}

# Hybrid Runbook Worker Group
resource "azurerm_automation_hybrid_runbook_worker_group" "this" {
  name                    = "hwg-${var.project_name}"
  resource_group_name     = azurerm_resource_group.this.name
  automation_account_name = azurerm_automation_account.this.name
}

# Register the VM as a Hybrid Runbook Worker in the group
resource "azurerm_automation_hybrid_runbook_worker" "this" {
  resource_group_name     = azurerm_resource_group.this.name
  automation_account_name = azurerm_automation_account.this.name
  worker_group_name       = azurerm_automation_hybrid_runbook_worker_group.this.name
  vm_resource_id          = azurerm_linux_virtual_machine.this.id
  worker_id               = "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
}

# Install the HybridWorker agent on the VM via extension
resource "azurerm_virtual_machine_extension" "hybrid_worker" {
  name                 = "HybridWorkerExtension"
  virtual_machine_id   = azurerm_linux_virtual_machine.this.id
  publisher            = "Microsoft.Azure.Automation.HybridWorker"
  type                 = "HybridWorkerForLinux"
  type_handler_version = "1.1"
  auto_upgrade_minor_version = true

  settings = jsonencode({
    AutomationAccountURL = azurerm_automation_account.this.hybrid_service_url
  })

  tags = var.tags

  depends_on = [
    azurerm_automation_hybrid_runbook_worker.this,
    azurerm_role_assignment.vm_system_automation_contributor
  ]
}

# Runbook: NFS Backup script
resource "azurerm_automation_runbook" "nfs_backup" {
  name                    = "Backup-NFSFileShares"
  location                = azurerm_resource_group.this.location
  resource_group_name     = azurerm_resource_group.this.name
  automation_account_name = azurerm_automation_account.this.name
  log_verbose             = true
  log_progress            = true
  runbook_type            = "PowerShell72"

  content = file("${path.module}/scripts/backup-nfs.ps1")

  tags = var.tags
}

# Schedule: daily at 2:00 AM
resource "azurerm_automation_schedule" "daily_backup" {
  name                    = "schedule-daily-nfs-backup"
  resource_group_name     = azurerm_resource_group.this.name
  automation_account_name = azurerm_automation_account.this.name
  frequency               = "Day"
  interval                = 1
  timezone                = "Europe/Madrid"
  start_time              = "${formatdate("YYYY-MM-DD", timeadd(timestamp(), "24h"))}T02:00:00+01:00"
  description             = "Daily NFS backup at 02:00 CET"

  lifecycle {
    ignore_changes = [start_time]
  }
}

# Link runbook to schedule, targeting the Hybrid Worker Group
resource "azurerm_automation_job_schedule" "nfs_backup" {
  resource_group_name     = azurerm_resource_group.this.name
  automation_account_name = azurerm_automation_account.this.name
  schedule_name           = azurerm_automation_schedule.daily_backup.name
  runbook_name            = azurerm_automation_runbook.nfs_backup.name

  parameters = {
    sourcepath      = "/mnt/nfs"
    destinationpath = "/mnt/backup"
  }

  run_on = azurerm_automation_hybrid_runbook_worker_group.this.name
}
