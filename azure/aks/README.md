# Azure Kubernetes Service (AKS) automation

Status: Design only. Infrastructure deployment and pipeline validation are not yet verified.

## Architecture

A dedicated lab resource group owns the AKS virtual network, node subnet, user-assigned managed identity and AKS cluster. AKS creates a separate managed node resource group. Use Azure CNI Overlay, non-overlapping service and pod CIDRs, a private API endpoint, Kubernetes RBAC and a Linux system node pool. The cluster identity receives only the subnet permissions required for networking. Use Microsoft Entra integration and disable local accounts; access the private API from an authorised network when workload testing is introduced.

Proposed lab defaults (subject to regional SKU and quota checks): UK South, VNet 10.40.0.0/16, node subnet 10.40.1.0/24, pod CIDR 10.244.0.0/16, service CIDR 10.41.0.0/16 and DNS 10.41.0.10. Use the Free AKS management tier with a small supported system VM size; nodes, disks, networking and monitoring may still incur charges. Keep monitoring opt-in for the lab.

## Planned file structure

```text
azure/aks/
  README.md
  terraform/
    versions.tf
    providers.tf
    main.tf
    networking.tf
    identity.tf
    aks.tf
    variables.tf
    outputs.tf
    terraform.tfvars.example
    .gitignore
pipelines/azure-devops/
  aks-plan.yml
  aks-delete.yml (later milestone)
.github/workflows/
  azure-aks.yml (later milestone)
```

## Delivery and controls

1. Develop on feature/azure-aks-automation; do not modify VM or SQL automation.
2. Azure DevOps: manual trigger, Terraform init, format check, validate and plan using existing federated Azure authentication. Use a dedicated AKS working directory and state. Do not execute apply during this milestone.
3. Review the plan, check region/version/SKU availability and quota before enabling deployment. Keep credentials and sensitive state/plan contents out of the public repository. Use restricted state/artifact access.
4. Future milestone: manual approval and apply the exact reviewed plan, verify AKS and networking, then implement guarded cleanup of the specific AKS lab and managed dependencies.
5. Mirror the workflow in GitHub Actions later with independent backend state and resource names. Never use one CI system to delete a lab created by the other.

## Acceptance criteria

- Terraform fmt and validate succeed.
- ADO plan succeeds without provisioning resources and only proposes AKS-specific changes.
- No existing VM/SQL resources or shared network are altered.
- Deployment and cleanup evidence are captured separately in a later milestone.
