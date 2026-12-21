# Shared portfolio lab networking

The common Azure DevOps template `pipelines/azure-devops/templates/ensure-network.yml` is called by workload pipelines. It does not queue a second pipeline.

- UK South: `rg-portfolio-network-lab`, `vnet-portfolio-lab`, 10.10.0.0/16, four workload subnets (VM, AKS, private endpoints, delegated SQL MI).
- VM and storage resource groups are separate. VM NICs reference the VM subnet; storage Blob uses a private endpoint and shared private DNS zone.
- Plan-only never creates networking. Apply creates the baseline only if absent; subsequent runs verify and reuse it. Network preview and apply are part of provisioning, not a standalone pipeline.
- NAT and its public IP are optional and billable; the first VM deployment may request them. An existing network without NAT must be recreated after cleanup or deliberately managed using persistent state before adding NAT.
- This is a disposable create-once lab, not a production state management pattern. No new remote backend is created; the shared network's local Terraform state is not retained. Do not run updates or concurrent provisioning/cleanup; serialize lab runs. For long-lived environments use dedicated remote state and locking. On partial failure inspect the dedicated RG and clean it up before retrying. Existing deployed legacy VM groups must be cleaned up before migrating this code.
- Delete workload groups before the network group; all cleanup requires portfolioLab=true and an explicit reviewed target.
- AKS/SQL service implementations remain future work; their subnet reservations exist now.

## Cleanup

Run azure-vm-delete.yml or azure-storage-delete.yml for a single group; use azure-master-cleanup.yml for all supported lab groups. Defaults to preview only. Explicit deletion plus manual approval is required; shared networking is removed last and group names, tags and inventory are rechecked. The existing azure-lab-cleanup.yml remains legacy; prefer the new pipelines for this design. Do not use these pipelines for persistent Terraform-managed environments.
