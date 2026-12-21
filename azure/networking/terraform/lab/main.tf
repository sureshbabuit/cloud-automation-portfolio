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

variable "create_nat" {
  type    = bool
  default = false
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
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

resource "azurerm_private_dns_zone" "blob" {
  name                = "privatelink.blob.core.windows.net"
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "blob" {
  name                  = "link-portfolio-vnet"
  resource_group_name   = azurerm_resource_group.lab.name
  private_dns_zone_name = azurerm_private_dns_zone.blob.name
  virtual_network_id    = azurerm_virtual_network.lab.id
}

resource "azurerm_public_ip" "nat" {
  count               = var.create_nat ? 1 : 0
  name                = "pip-portfolio-network-nat"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway" "lab" {
  count               = var.create_nat ? 1 : 0
  name                = "nat-portfolio-network-lab"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  sku_name            = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway_public_ip_association" "lab" {
  count                = var.create_nat ? 1 : 0
  nat_gateway_id       = azurerm_nat_gateway.lab[0].id
  public_ip_address_id = azurerm_public_ip.nat[0].id
}

resource "azurerm_subnet_nat_gateway_association" "vm" {
  count          = var.create_nat ? 1 : 0
  subnet_id      = azurerm_subnet.workload["snet-vm"].id
  nat_gateway_id = azurerm_nat_gateway.lab[0].id
}

output "subnet_ids" {
  value = { for name, subnet in azurerm_subnet.workload : name => subnet.id }
}
