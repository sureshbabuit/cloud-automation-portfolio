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

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-portfolio-vm-lab"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  address_space       = ["10.42.0.0/16"]
}

resource "azurerm_subnet" "vm" {
  name                 = "workload"
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = ["10.42.1.0/24"]
}

resource "azurerm_network_interface" "vm" {
  name                = "nic-portfolio-vm-lab"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.vm.id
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
