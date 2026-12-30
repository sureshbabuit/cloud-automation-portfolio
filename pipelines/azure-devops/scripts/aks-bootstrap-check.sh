#!/usr/bin/env bash
# Validate the dedicated externally managed AKS group before planning or applying.
set -euo pipefail
rg="${1:?resource group required}"
region="${2:?location required}"
[[ "$region" == uksouth || "$region" == ukwest ]]
test "$rg" = "rg-portfolio-aks-ado-$region"
az group show -n "$rg" -o json | jq -e --arg region "$region" '
  .location == $region and
  .tags.project == "cloud-automation-portfolio" and
  .tags.workload == "aks" and .tags.environment == "lab" and
  .tags.managed_by == "bootstrap" and .tags.ci_owner == "azure-devops"
' >/dev/null
test "$(az resource list -g "$rg" --query 'length(@)' -o tsv)" = 0
echo "Verified empty dedicated AKS bootstrap resource group: $rg"
