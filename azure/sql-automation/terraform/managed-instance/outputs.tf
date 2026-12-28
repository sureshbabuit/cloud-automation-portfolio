output "resource_group_name" {
  value = azurerm_resource_group.lab.name
}

output "managed_instance_name" {
  value = azapi_resource.mi.name
}
