# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "vm_public_ip" {
  description = "Public IP of the Linux VM (SSH access)"
  value       = azurerm_public_ip.vm.ip_address
}

output "vm_private_ip" {
  description = "Private IP of the Linux VM"
  value       = azurerm_network_interface.vm.private_ip_address
}

output "storage_account_name" {
  value = azurerm_storage_account.nfs.name
}

output "nfs_share_endpoints" {
  description = "NFS mount endpoints for each share"
  value = {
    for name, share in azurerm_storage_share.nfs_shares :
    name => "${azurerm_storage_account.nfs.name}.file.core.windows.net:/${azurerm_storage_account.nfs.name}/${name}"
  }
}

output "automation_account_name" {
  value = azurerm_automation_account.this.name
}

output "hybrid_worker_group_name" {
  value = azurerm_automation_hybrid_runbook_worker_group.this.name
}

output "log_analytics_workspace_id" {
  value = azurerm_log_analytics_workspace.this.id
}

output "ssh_command" {
  description = "SSH command to connect to the VM"
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.vm.ip_address}"
}

# --- Second VM (manual HRW) ---

output "vm2_public_ip" {
  description = "Public IP of the second Linux VM (SSH access)"
  value       = azurerm_public_ip.vm2.ip_address
}

output "vm2_private_ip" {
  description = "Private IP of the second Linux VM"
  value       = azurerm_network_interface.vm2.private_ip_address
}

output "ssh_command_vm2" {
  description = "SSH command to connect to VM2"
  value       = "ssh ${var.admin_username}@${azurerm_public_ip.vm2.ip_address}"
}
