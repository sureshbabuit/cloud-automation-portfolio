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
    environment = "lab"
    project     = "cloud-automation-portfolio"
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

output "storage_account_id" {
  value = module.storage_account.id
}

output "storage_account_name" {
  value = module.storage_account.name
}
