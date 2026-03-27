# -----------------------------------------------------------------------------
# Linux VM - acts as the Hybrid Runbook Worker that executes backup tasks
# Uses cloud-init to mount NFS shares and install required packages
# -----------------------------------------------------------------------------

# Public IP for SSH access (lab only)
resource "azurerm_public_ip" "vm" {
  name                = "pip-vm-${var.project_name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-vm-${var.project_name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.vm.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm.id
  }
}

# User-assigned managed identity for the VM (used by Hybrid Worker + Azure access)
resource "azurerm_user_assigned_identity" "vm" {
  name                = "id-vm-${var.project_name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = var.tags
}

resource "azurerm_linux_virtual_machine" "this" {
  name                = "vm-${var.project_name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  size                = var.vm_size
  admin_username      = var.admin_username

  network_interface_ids = [azurerm_network_interface.vm.id]

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.admin_ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  identity {
    type         = "SystemAssigned, UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.vm.id]
  }

  custom_data = base64encode(templatefile("${path.module}/scripts/cloud-init.yaml", {
    storage_account_name = azurerm_storage_account.nfs.name
    nfs_share_names      = var.nfs_share_names
  }))

  tags = var.tags
}

# Grant the VM identity "Contributor" on the Automation Account (for HRW registration)
resource "azurerm_role_assignment" "vm_automation_contributor" {
  scope                = azurerm_automation_account.this.id
  role_definition_name = "Automation Contributor"
  principal_id         = azurerm_user_assigned_identity.vm.principal_id
}

# Grant the VM system-assigned identity "Automation Contributor" (needed by HRW extension)
resource "azurerm_role_assignment" "vm_system_automation_contributor" {
  scope                = azurerm_automation_account.this.id
  role_definition_name = "Automation Contributor"
  principal_id         = azurerm_linux_virtual_machine.this.identity[0].principal_id
}
