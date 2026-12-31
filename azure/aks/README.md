# Azure Kubernetes Service (AKS) automation

Status: Terraform-managed resource-group lifecycle implemented on the AKS feature branch. Validate, plan, apply and cleanup require pipeline verification.

## Architecture

A dedicated build-specific resource group (`rg-portfolio-aks-ado-<BuildId>`) contains the VNet, node subnet, user-assigned managed identity and AKS cluster. AKS creates a separate managed node resource group. Azure CNI Overlay, isolated CIDRs, a private API endpoint, Entra integration, Azure RBAC and disabled local accounts are used. The AKS cluster identity receives Network Contributor at the node subnet only.

Lab defaults: UK South, VNet 10.40.0.0/16, node subnet 10.40.1.0/24, pod CIDR 10.244.0.0/16, service CIDR 10.41.0.0/16 and DNS 10.41.0.10. Free AKS management tier, one Standard_D4s_v4 system node; nodes, disks and networking may incur charges. SKU availability and quota are checked but do not guarantee regional capacity.

## Prerequisite (one-time, outside the deployment lifecycle)

The existing Azure DevOps federated service connection needs permission to create/delete the lab resource group and deploy its resources, and a restricted role-assignment delegation to create/delete only Network Contributor assignments for service principals. The AKS managed identity receives its permission from Terraform during deployment. The service connection, federation, and subscription-level delegation are not deleted with the lab.

## Azure DevOps

1. Use the AKS feature branch, the `aks-plan.yml` pipeline, correct subscription ID and an existing Entra administrator group object ID. Review budget and use the manual `plan` or `apply` mode.
2. Validate, preflight the new group and node group, SKU and quota; review a create-only Terraform plan containing six managed resources, including the resource group.
3. Apply mode requires manual approval of the exact saved plan. Verify AKS provisioning status and retain restricted state artifacts for recovery.
4. To clean up, run `aks-delete.yml` in preview mode with the original deployment Build ID, region and subscription ID. The build-specific layout (parameter value `legacy`, now the default) validates the specific AKS lab. After reviewing the inventory, run delete mode and approve the manual gate. Cleanup removes the cluster, its managed node group and the build-specific resource group. Historical fixed bootstrap layout is retained for older deployments only.
5. Do not deploy or delete VM, SQL or shared networking resources. GitHub Actions must use independent names and state.

The old build-79 recovery modes are retired because their infrastructure was cleaned up. Start a fresh deployment rather than reuse its old local state.
