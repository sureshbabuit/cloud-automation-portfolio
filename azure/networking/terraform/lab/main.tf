terraform {
  required_version = ">= 1.8, < 2.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

variable "subscription_id" {
  type = string
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

locals {
  tags = {
    portfolioLab = "true"
    project      = "cloud-automation-portfolio"
    environment  = "lab"
    labType      = "network"
  }
  subnets = {
    "snet-vm"                = "10.10.1.0/24"
    "snet-private-endpoints" = "10.10.2.0/24"
    "snet-sql-mi"            = "10.10.3.0/24"
    "snet-aks"               = "10.10.16.0/20"
  }
}

resource "azurerm_resource_group" "lab" {
  name     = "rg-portfolio-network-lab"
  location = "uksouth"
  tags     = local.tags
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-portfolio-lab"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  address_space       = ["10.10.0.0/16"]
  tags                = local.tags
}

resource "azurerm_subnet" "workload" {
  for_each             = local.subnets
  name                 = each.key
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = [each.value]

  dynamic "delegation" {
    for_each = each.key == "snet-sql-mi" ? [1] : []
    content {
      name = "sql-mi"
      service_delegation {
        name    = "Microsoft.Sql/managedInstances"
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }
  }
}

output "subnet_ids" {
  value = { for name, subnet in azurerm_subnet.workload : name => subnet.id }
}
