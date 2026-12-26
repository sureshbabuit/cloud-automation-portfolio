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

variable "lab_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{1,12}$", var.lab_id))
    error_message = "Use the numeric Azure DevOps build ID."
  }
}

variable "entra_admin_object_id" {
  type = string
}

variable "entra_admin_login" {
  type = string
}

provider "azurerm" {
  features {}
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

data "azurerm_client_config" "current" {}

locals {
  tags = {
    portfolioLab = "true"
    project      = "cloud-automation-portfolio"
    environment  = "lab"
    labType      = "sql"
  }
}

resource "azurerm_resource_group" "lab" {
  name     = "rg-portfolio-sql-lab-${var.lab_id}"
  location = "uksouth"
  tags     = local.tags
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-portfolio-sql-lab"
  resource_group_name = azurerm_resource_group.lab.name
  location            = azurerm_resource_group.lab.location
  address_space       = ["10.20.0.0/16"]
  tags                = local.tags
}

resource "azurerm_subnet" "private_endpoints" {
  name                 = "snet-private-endpoints"
  virtual_network_name = azurerm_virtual_network.lab.name
  resource_group_name  = azurerm_resource_group.lab.name
  address_prefixes     = ["10.20.1.0/24"]
}

resource "azurerm_subnet" "client" {
  name                 = "snet-client"
  virtual_network_name = azurerm_virtual_network.lab.name
  resource_group_name  = azurerm_resource_group.lab.name
  address_prefixes     = ["10.20.2.0/24"]
}

resource "azurerm_mssql_server" "lab" {
  name                          = "sql-portfolio-${substr(sha256(var.subscription_id), 0, 8)}-${var.lab_id}"
  resource_group_name           = azurerm_resource_group.lab.name
  location                      = azurerm_resource_group.lab.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = false
  tags                          = local.tags

  azuread_administrator {
    login_username              = var.entra_admin_login
    object_id                   = var.entra_admin_object_id
    tenant_id                   = data.azurerm_client_config.current.tenant_id
    azuread_authentication_only = true
  }
}

resource "azurerm_mssql_database" "lab" {
  name                 = "sqldb-portfolio-lab"
  server_id            = azurerm_mssql_server.lab.id
  sku_name             = "Basic"
  max_size_gb          = 2
  storage_account_type = "Local"
  tags                 = local.tags
}

resource "azurerm_private_dns_zone" "sql" {
  name                = "privatelink.database.windows.net"
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "sql" {
  name                  = "sql-lab-vnet-link"
  resource_group_name   = azurerm_resource_group.lab.name
  private_dns_zone_name = azurerm_private_dns_zone.sql.name
  virtual_network_id    = azurerm_virtual_network.lab.id
  registration_enabled  = false
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "sql" {
  name                = "pe-portfolio-sql-lab"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  subnet_id           = azurerm_subnet.private_endpoints.id
  tags                = local.tags

  private_service_connection {
    name                           = "sql-connection"
    private_connection_resource_id = azurerm_mssql_server.lab.id
    subresource_names              = ["sqlServer"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "sql"
    private_dns_zone_ids = [azurerm_private_dns_zone.sql.id]
  }
}

output "server_fqdn" {
  value = azurerm_mssql_server.lab.fully_qualified_domain_name
}

output "resource_group_name" {
  value = azurerm_resource_group.lab.name
}
