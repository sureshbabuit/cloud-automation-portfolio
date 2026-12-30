resource "azurerm_kubernetes_cluster" "aks" {
  name                              = "aks-${var.name_prefix}"
  location                          = data.azurerm_resource_group.aks.location
  resource_group_name               = data.azurerm_resource_group.aks.name
  node_resource_group               = "rg-${var.name_prefix}-nodes"
  dns_prefix                        = var.name_prefix
  sku_tier                          = "Free"
  private_cluster_enabled           = true
  local_account_disabled            = true
  role_based_access_control_enabled = true

  default_node_pool {
    name           = "system"
    vm_size        = var.node_vm_size
    node_count     = var.node_count
    vnet_subnet_id = azurerm_subnet.nodes.id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  azure_active_directory_role_based_access_control {
    admin_group_object_ids = var.admin_group_object_ids
    azure_rbac_enabled     = true
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.41.0.0/16"
    dns_service_ip      = "10.41.0.10"
  }

  tags       = local.tags
  depends_on = [azurerm_role_assignment.subnet]
}
