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
