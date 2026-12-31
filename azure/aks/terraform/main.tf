locals {
  tags = {
    project     = "cloud-automation-portfolio"
    workload    = "aks"
    environment = "lab"
    managed_by  = "terraform"
    ci_owner    = "azure-devops"
  }
}

resource "azurerm_resource_group" "aks" {
  name     = "rg-${var.name_prefix}"
  location = var.location
  tags     = local.tags
}
