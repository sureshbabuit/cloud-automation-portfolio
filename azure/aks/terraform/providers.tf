provider "azurerm" {
  features {}

  # Plan-only lab: do not register providers as a side effect.
  resource_provider_registrations = "none"
}
