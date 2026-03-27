# -----------------------------------------------------------------------------
# Azure Monitor: Alert rules for backup job failures
# -----------------------------------------------------------------------------

resource "azurerm_monitor_action_group" "ops_team" {
  name                = "ag-ops-${var.project_name}"
  resource_group_name = azurerm_resource_group.this.name
  short_name          = "OpsBackup"
  tags                = var.tags

  email_receiver {
    name          = "ops-email"
    email_address = var.alert_email
  }
}

# Alert: Automation Job Failed
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "backup_failed" {
  name                = "alert-nfs-backup-failed"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  description         = "NFS Backup runbook job failed on Hybrid Worker"
  severity            = 1
  enabled             = true
  tags                = var.tags

  scopes                    = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency      = "PT5M"
  window_duration           = "PT5M"
  skip_query_validation     = false
  auto_mitigation_enabled   = true

  criteria {
    query = <<-QUERY
      AzureDiagnostics
      | where ResourceProvider == "MICROSOFT.AUTOMATION"
      | where Category == "JobLogs"
      | where ResultType == "Failed"
      | where RunbookName_s == "Backup-NFSFileShares"
      | project TimeGenerated, RunbookName_s, ResultType, JobId_g
    QUERY

    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.ops_team.id]
  }

  depends_on = [azurerm_log_analytics_linked_service.automation]
}

# Alert: Backup runbook not executed in 26 hours (missed schedule)
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "backup_missed" {
  name                = "alert-nfs-backup-missed"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  description         = "NFS Backup runbook did not execute in the last 26 hours"
  severity            = 2
  enabled             = true
  tags                = var.tags

  scopes                    = [azurerm_log_analytics_workspace.this.id]
  evaluation_frequency      = "PT1H"
  window_duration           = "P1D"
  skip_query_validation     = false
  auto_mitigation_enabled   = true

  criteria {
    query = <<-QUERY
      AzureDiagnostics
      | where ResourceProvider == "MICROSOFT.AUTOMATION"
      | where Category == "JobLogs"
      | where RunbookName_s == "Backup-NFSFileShares"
      | where ResultType == "Completed"
      | summarize LastRun = max(TimeGenerated)
      | where LastRun < ago(26h)
    QUERY

    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0

    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }

  action {
    action_groups = [azurerm_monitor_action_group.ops_team.id]
  }

  depends_on = [azurerm_log_analytics_linked_service.automation]
}
