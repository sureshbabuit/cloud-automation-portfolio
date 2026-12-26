output "server_fqdn" {
  value = azurerm_mssql_server.lab.fully_qualified_domain_name
}

output "resource_group_name" {
  value = azurerm_resource_group.lab.name
}
