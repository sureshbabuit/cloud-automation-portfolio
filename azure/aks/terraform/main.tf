locals {
  tags = {
    project     = "cloud-automation-portfolio"
    workload    = "aks"
    environment = "lab"
    managed_by  = "terraform"
    ci_owner    = "azure-devops"
  }
}

data "azurerm_resource_group" "aks" {
  name = "rg-portfolio-aks-ado-${var.location}"
}
