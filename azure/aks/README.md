# Azure Kubernetes Service (AKS) automation

Status: AKS-only provisioning and deletion were verified in builds 88 and 90. Optional agent and Helm lifecycle is implemented for review; live agent-enabled execution has not been verified.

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

## Optional private agent and application delivery

The Azure DevOps AKS plan pipeline defaults to the optional agent VM (2 vCPU in addition to the 4-vCPU node). Terraform itself defaults to disabled. No public IP on the VM, inbound access, SSH private key, or registration credential in Terraform state. The dedicated NAT gateway provides outbound HTTPS.

One-time prerequisites (administrator must approve before a live test):

- Create a dedicated self-hosted Azure DevOps agent pool named `portfolio-aks-private`; restrict its use to trusted AKS lab pipelines. Authorize the pipeline to use this pool. Do not enable open access.
- Configure secret pipeline variable `AKS_AGENT_PAT` for the provisioning and cleanup pipelines, with Agent Pools (Read & manage) scope and pool administrator permission limited to that dedicated pool. Rotate/revoke after the lab; do not commit it. Configure `AKS_AGENT_VERSION` and `AKS_AGENT_SHA256` with a supported Linux x64 agent release and its independently verified SHA-256. No secret is required for validate/plan.
- Authorize the existing ARM connection for managed VM Run Command create/read/delete on the isolated lab VM. Registration is performed via protected Run Command parameters, not SSH or Terraform custom data. A new disposable VM runs the agent under a non-root user.
- Create and authorize a separate WIF service connection named `azure-aks-helm-wif`. For each fresh cluster, an authorized administrator must bootstrap the `portfolio-apps` namespace and grant this identity Cluster User at the exact cluster scope and Azure Kubernetes Service RBAC Writer at the exact namespace scope. Do not grant cluster admin to the application identity, expose the API, or bypass local-account settings. The namespace/identity bootstrap and pool setup are not automated by this branch.
- Keep separate provisioning, Helm and cleanup pipelines; configure their YAML paths to `aks-plan.yml`, `aks-helm.yml`, `aks-delete.yml`. ADO agent demand pins live Helm actions to the exact original Build ID. Avoid concurrent application/cleanup runs on one lab.

Workflow:

1. Run Validate, then Plan with the desired agent checkbox. Review quota, expected subscription, Entra group, cost and inventory. Agent-enabled Apply additionally requires explicit `allowAgentLifecycleApply` opt-in after the above prerequisites and approval of the exact plan; the RegisterAgent stage verifies the exact VM is online in the dedicated pool.
2. Run Helm Validate (default), or select Deploy for atomic install/upgrade of the packaged NGINX chart. Set original Build ID and subscription; approve the live stage. Rollback requires an explicit revision. Helm uses temporary non-admin kubeconfig and the dedicated WIF identity.
3. Helm-only cleanup: run Helm pipeline in Uninstall mode, with the same original Build ID/subscription; it verifies the release is absent and retains infrastructure.
4. Full cleanup: run infrastructure deletion preview, then Delete with agentEnabled checked for an agent-enabled lab. Inventory is matched, approval is required, application is uninstalled on the exact agent, service and registration are removed using the hosted controller, and the unchanged inventory is verified before deleting the isolated AKS resources. AKS-only historical cleanup remains supported with agentEnabled unchecked.
5. If registration, Helm access or deregistration fails, deletion fails closed. A partially provisioned VM or stale/offline agent requires administrator recovery before retrying. Never bypass inventory/deregistration guards or use a different lab's agent. Live test still pending; ADO hosted validation consumes build minutes but creates no Azure resources.

References: [Linux agent](https://learn.microsoft.com/azure/devops/pipelines/agents/linux-agent), [Linux managed Run Command](https://learn.microsoft.com/azure/virtual-machines/linux/run-command-managed), [AKS Azure RBAC](https://learn.microsoft.com/azure/aks/manage-azure-rbac).
