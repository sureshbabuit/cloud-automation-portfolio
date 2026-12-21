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
  subscription_id     = var.subscription_id
  storage_use_azuread = true
}

variable "subscription_id" {
  type        = string
  description = "Azure subscription ID supplied at runtime."
}

variable "storage_account_name" {
  type        = string
  description = "Globally unique storage account name."
}

variable "resource_group_name" {
  type    = string
  default = "rg-portfolio-storage-lab"
}

variable "location" {
  type    = string
  default = "uksouth"
}

variable "replication_type" {
  type    = string
  default = "LRS"
}

resource "azurerm_resource_group" "lab" {
  name     = var.resource_group_name
  location = var.location
  tags = {
    environment  = "lab"
    project      = "cloud-automation-portfolio"
    portfolioLab = "true"
    labType      = "storage"
  }
}

module "storage_account" {
  source              = "../../modules/storage-account"
  name                = var.storage_account_name
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  replication_type    = var.replication_type
  tags                = azurerm_resource_group.lab.tags
}

locals {
  subnet_id   = "/subscriptions/${var.subscription_id}/resourceGroups/rg-portfolio-network-lab/providers/Microsoft.Network/virtualNetworks/vnet-portfolio-lab/subnets/snet-private-endpoints"
  dns_zone_id = "/subscriptions/${var.subscription_id}/resourceGroups/rg-portfolio-network-lab/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"
}

resource "azurerm_private_endpoint" "blob" {
  name                = "pe-${var.storage_account_name}-blob"
  resource_group_name = azurerm_resource_group.lab.name
  location            = "uksouth"
  subnet_id           = local.subnet_id
  tags                = azurerm_resource_group.lab.tags

  private_service_connection {
    name                           = "blob"
    private_connection_resource_id = module.storage_account.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "blob"
    private_dns_zone_ids = [local.dns_zone_id]
  }
}

output "storage_account_id" {
  value = module.storage_account.id
}

output "storage_account_name" {
  value = module.storage_account.name
}
