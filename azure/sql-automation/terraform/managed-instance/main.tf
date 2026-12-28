terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

provider "azapi" {
  subscription_id = var.subscription_id
}

variable "subscription_id" {
  type = string
}
variable "location" {
  type    = string
  default = "ukwest"
  validation {
    condition     = contains(["ukwest", "uksouth"], var.location)
    error_message = "Choose ukwest or uksouth for the SQL MI lab."
  }
}


variable "lab_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{1,12}$", var.lab_id))
    error_message = "Use a numeric Azure DevOps build ID."
  }
}

variable "entra_admin_object_id" {
  type = string
}

variable "entra_admin_login" {
  type = string
}

data "azurerm_client_config" "current" {}

locals {
  tags = {
    portfolioLab = "true"
    project      = "cloud-automation-portfolio"
    environment  = "lab"
    labType      = "sql-mi"
  }
}

resource "azurerm_resource_group" "lab" {
  name     = "rg-portfolio-sql-mi-lab-${var.lab_id}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-portfolio-sql-mi-lab"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  address_space       = ["10.21.0.0/16"]
  tags                = local.tags
}

resource "azurerm_subnet" "mi" {
  name                 = "snet-managed-instance"
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = ["10.21.1.0/27"]
  delegation {
    name = "sql-managed-instance"
    service_delegation {
      name    = "Microsoft.Sql/managedInstances"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action", "Microsoft.Network/virtualNetworks/subnets/prepareNetworkPolicies/action", "Microsoft.Network/virtualNetworks/subnets/unprepareNetworkPolicies/action"]
    }
  }
}

resource "azurerm_subnet" "client" {
  name                 = "snet-client"
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = ["10.21.2.0/24"]
}

resource "azurerm_network_security_group" "mi" {
  name                = "nsg-portfolio-sql-mi"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  tags                = local.tags
  lifecycle {
    ignore_changes = [security_rule]
  }
}

resource "azurerm_route_table" "mi" {
  name                = "rt-portfolio-sql-mi"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  tags                = local.tags
  lifecycle {
    ignore_changes = [route]
  }
}

resource "azurerm_subnet_network_security_group_association" "mi" {
  subnet_id                 = azurerm_subnet.mi.id
  network_security_group_id = azurerm_network_security_group.mi.id
}

resource "azurerm_subnet_route_table_association" "mi" {
  subnet_id      = azurerm_subnet.mi.id
  route_table_id = azurerm_route_table.mi.id
}

# The bootstrap password is ephemeral and is never stored in a plan or state.
ephemeral "random_password" "bootstrap" {
  length           = 32
  special          = true
  override_special = "!@#%_+-="
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
}

# AzAPI explicitly requests the free pricing model; no paid fallback.
resource "azapi_resource" "mi" {
  type      = "Microsoft.Sql/managedInstances@2025-01-01"
  name      = "mi-portfolio-${substr(sha256(var.subscription_id), 0, 8)}-${var.lab_id}"
  parent_id = azurerm_resource_group.lab.id
  location  = azurerm_resource_group.lab.location
  tags      = local.tags
  identity {
    type = "SystemAssigned"
  }
  body = {
    sku = {
      name = "GP_Gen5"
      tier = "GeneralPurpose"
    }
    properties = {
      administratorLogin        = "sqlbootstrapadmin"
      subnetId                  = azurerm_subnet.mi.id
      vCores                    = 4
      storageSizeInGB           = 64
      licenseType               = "LicenseIncluded"
      pricingModel              = "Freemium"
      isGeneralPurposeV2        = true
      publicDataEndpointEnabled = false
      minimalTlsVersion         = "1.2"
      administrators = {
        administratorType         = "ActiveDirectory"
        azureADOnlyAuthentication = true
        principalType             = "User"
        login                     = var.entra_admin_login
        sid                       = var.entra_admin_object_id
        tenantId                  = data.azurerm_client_config.current.tenant_id
      }
    }
  }
  sensitive_body = {
    properties = {
      administratorLoginPassword = ephemeral.random_password.bootstrap.result
    }
  }
  sensitive_body_version = {
    "properties.administratorLoginPassword" = "1"
  }
  depends_on = [
    azurerm_subnet_network_security_group_association.mi,
    azurerm_subnet_route_table_association.mi
  ]
  timeouts {
    create = "3h"
    delete = "3h"
  }
}

output "resource_group_name" {
  value = azurerm_resource_group.lab.name
}

output "managed_instance_name" {
  value = azapi_resource.mi.name
}
