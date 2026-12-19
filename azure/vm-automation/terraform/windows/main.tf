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

variable "resource_group_name" {
  type        = string
  description = "Dedicated resource group for this Windows lab run."
}

variable "admin_password" {
  type        = string
  sensitive   = true
  description = "Ephemeral Windows VM administrator password."
}

resource "azurerm_resource_group" "lab" {
  name     = var.resource_group_name
  location = "uksouth"
  tags     = { portfolioLab = "true" }
}

module "networking" {
  source = "../../../networking/modules/vnet"

  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  vnet_name           = "vnet-portfolio-vm-lab"
  vnet_cidr           = "10.42.0.0/16"
  subnet_name         = "workload"
  subnet_cidr         = "10.42.1.0/24"
}

moved {
  from = azurerm_virtual_network.lab
  to   = module.networking.azurerm_virtual_network.lab
}

moved {
  from = azurerm_subnet.vm
  to   = module.networking.azurerm_subnet.vm
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-portfolio-vm-lab"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = module.networking.subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_windows_virtual_machine" "lab" {
  name                  = "vm-portfolio-win"
  computer_name         = "portfolio-win"
  resource_group_name   = azurerm_resource_group.lab.name
  location              = azurerm_resource_group.lab.location
  size                  = "Standard_B2s"
  admin_username        = "azureadmin"
  admin_password        = var.admin_password
  network_interface_ids = [azurerm_network_interface.vm.id]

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

output "private_ip_address" {
  value = azurerm_network_interface.vm.private_ip_address
}
