terraform {
  required_version = ">= 1.8, < 2.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  type        = string
  description = "Azure lab subscription ID."
}

variable "lab_name" {
  type = string
}

variable "targets" {
  type = set(string)
  validation {
    condition     = length(var.targets) > 0 && length(setsubtract(var.targets, ["ubuntu", "rhel", "windows"])) == 0
    error_message = "Select ubuntu, rhel or windows."
  }
}

variable "admin_password" {
  type      = string
  sensitive = true
  default   = null
}

resource "azurerm_resource_group" "lab" {
  name     = var.lab_name
  location = "uksouth"
  tags = {
    portfolioLab = "true"
    labType      = "ansible-v1"
  }
}

locals {
  shared_vm_subnet_id = "/subscriptions/${var.subscription_id}/resourceGroups/rg-portfolio-network-lab/providers/Microsoft.Network/virtualNetworks/vnet-portfolio-lab/subnets/snet-vm"
}


locals {
  rg     = azurerm_resource_group.lab.name
  region = azurerm_resource_group.lab.location
  names  = { ubuntu = "vm-portfolio-lab", rhel = "vm-portfolio-rhel", windows = "vm-portfolio-win" }
}

resource "azurerm_network_interface" "vm" {
  for_each            = var.targets
  name                = "nic-${each.key}"
  location            = local.region
  resource_group_name = local.rg

  ip_configuration {
    name                          = "internal"
    subnet_id                     = local.shared_vm_subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "lab" {
  for_each                        = setsubtract(var.targets, ["windows"])
  name                            = local.names[each.key]
  resource_group_name             = local.rg
  location                        = local.region
  size                            = "Standard_B2s"
  admin_username                  = "azureadmin"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.vm[each.key].id]

  admin_ssh_key {
    username   = "azureadmin"
    public_key = trimspace(file("${path.module}/../../../../shared/keys/vm-lab.pub"))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = each.key == "ubuntu" ? "Canonical" : "RedHat"
    offer     = each.key == "ubuntu" ? "ubuntu-24_04-lts" : "RHEL"
    sku       = each.key == "ubuntu" ? "server" : "9-lvm-gen2"
    version   = "latest"
  }
}

resource "azurerm_windows_virtual_machine" "lab" {
  count                 = contains(var.targets, "windows") ? 1 : 0
  name                  = "vm-portfolio-win"
  computer_name         = "portfolio-win"
  resource_group_name   = azurerm_resource_group.lab.name
  location              = azurerm_resource_group.lab.location
  size                  = "Standard_B2s"
  admin_username        = "azureadmin"
  admin_password        = var.admin_password
  network_interface_ids = [azurerm_network_interface.vm["windows"].id]

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-g2"
    version   = "latest"
  }
}

output "private_ips" {
  value = { for os, nic in azurerm_network_interface.vm : os => nic.private_ip_address }
}
