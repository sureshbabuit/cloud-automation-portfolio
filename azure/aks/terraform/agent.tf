# Optional VM infrastructure only. Agent software/registration belongs to Helm CI.
# The ADO pipeline will explicitly select this option after safety checks are updated.
variable "enable_self_hosted_agent" {
  description = "Provision an isolated Ubuntu VM for private AKS application delivery."
  type        = bool
  default     = false
}

variable "agent_ssh_public_key" {
  description = "SSH public key only; private keys and agent credentials must not enter Terraform state."
  type        = string
  default     = ""
}

locals {
  agent_count = var.enable_self_hosted_agent ? 1 : 0
  agent_name  = "vm-${var.name_prefix}-agent"
}

resource "azurerm_subnet" "agent" {
  count                           = local.agent_count
  name                            = "snet-aks-agent"
  resource_group_name             = azurerm_resource_group.aks.name
  virtual_network_name            = azurerm_virtual_network.aks.name
  address_prefixes                = ["10.40.2.0/24"]
  default_outbound_access_enabled = false
}

resource "azurerm_network_security_group" "agent" {
  count               = local.agent_count
  name                = "nsg-${var.name_prefix}-agent"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  tags                = local.tags

  security_rule {
    name                       = "DenyInbound"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "agent" {
  count                     = local.agent_count
  subnet_id                 = azurerm_subnet.agent[count.index].id
  network_security_group_id = azurerm_network_security_group.agent[count.index].id
}

# Explicit outbound access for Azure DevOps and package repositories; no public IP on VM.
resource "azurerm_public_ip" "agent_egress" {
  count               = local.agent_count
  name                = "pip-${var.name_prefix}-agent-egress"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway" "agent" {
  count               = local.agent_count
  name                = "nat-${var.name_prefix}-agent"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  sku_name            = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway_public_ip_association" "agent" {
  count                = local.agent_count
  nat_gateway_id       = azurerm_nat_gateway.agent[count.index].id
  public_ip_address_id = azurerm_public_ip.agent_egress[count.index].id
}

resource "azurerm_subnet_nat_gateway_association" "agent" {
  count          = local.agent_count
  subnet_id      = azurerm_subnet.agent[count.index].id
  nat_gateway_id = azurerm_nat_gateway.agent[count.index].id

  depends_on = [azurerm_nat_gateway_public_ip_association.agent]
}

resource "azurerm_network_interface" "agent" {
  count               = local.agent_count
  name                = "nic-${var.name_prefix}-agent"
  location            = azurerm_resource_group.aks.location
  resource_group_name = azurerm_resource_group.aks.name
  tags                = local.tags

  ip_configuration {
    name                          = "private"
    subnet_id                     = azurerm_subnet.agent[count.index].id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "agent" {
  count                           = local.agent_count
  name                            = local.agent_name
  location                        = azurerm_resource_group.aks.location
  resource_group_name             = azurerm_resource_group.aks.name
  size                            = "Standard_B2s"
  admin_username                  = "azureuser"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.agent[count.index].id]
  tags                            = local.tags

  admin_ssh_key {
    username   = "azureuser"
    public_key = var.agent_ssh_public_key
  }

  os_disk {
    name                 = "osdisk-${var.name_prefix}-agent"
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
    disk_size_gb         = 30
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-jammy"
    sku       = "22_04-lts-gen2"
    version   = "latest"
  }

  lifecycle {
    precondition {
      condition     = length(trimspace(var.agent_ssh_public_key)) > 0
      error_message = "A valid SSH public key is required when the agent VM is enabled."
    }
  }

  depends_on = [azurerm_subnet_nat_gateway_association.agent, azurerm_subnet_network_security_group_association.agent]
}

output "agent_vm_name" {
  description = "Ubuntu VM name when provisioned; null for AKS-only runs."
  value       = try(azurerm_linux_virtual_machine.agent[0].name, null)
}
