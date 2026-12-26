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
