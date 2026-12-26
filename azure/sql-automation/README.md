# Azure SQL automation

Self-contained, create-once lab in UK South with an isolated resource group per Azure DevOps build. No dependency on the standalone networking pipeline.

## Architecture

- Dedicated virtual network: 10.20.0.0/16.
- Private endpoint subnet: 10.20.1.0/24.
- Reserved client subnet: 10.20.2.0/24 (no VM deployed by this workload).
- Azure SQL logical server with Microsoft Entra-only authentication and TLS 1.2; public networking disabled.
- Basic SKU SQL database (2 GB maximum), private endpoint and private DNS zone linked only to the dedicated VNet.

## Provisioning

Use `pipelines/azure-devops/azure-sql.yml` with the existing workload identity federation service connection. Validate is the default. Plan/apply require the target subscription and nominated Entra administrator. Apply requires manual review of exactly nine managed resource creates; no shared network is changed. SQL, private endpoint and DNS can incur charges; use a disposable lab and clean up after testing. The apply run publishes local Terraform state as a private pipeline artifact; retain it as needed, never commit it. This lab is not a production remote-state implementation.

## Decommissioning

Use `pipelines/azure-devops/azure-sql-deletion.yml` with the original provisioning build ID, expected subscription and preview mode. Review the resource inventory, then choose delete only for a disposable SQL lab. The manual approval gate and resource group name/tag/type checks protect unrelated resources. Deleting the dedicated resource group permanently removes the SQL database, server, endpoint/NIC, private DNS zone/link, VNet and both subnets. It does not delete any independently managed shared VNet or other workload. Do not add unrelated resources to this resource group.

## Verification

Validation checks Terraform formatting and configuration. Plan/apply and Azure resource verification require an authorised deployment. Private SQL connectivity should be tested from an authorised client connected to the dedicated network; provisioning alone is not a database connectivity test.
