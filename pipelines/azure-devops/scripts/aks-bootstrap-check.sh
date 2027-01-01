#!/usr/bin/env bash
# Ensure each deployment starts from a new, isolated Terraform-managed group.
set -euo pipefail
rg="${1:?resource group required}"
region="${2:?location required}"
prefix="${3:?build-specific prefix required}"
[[ "$region" == uksouth || "$region" == ukwest ]]
[[ "$prefix" =~ ^portfolio-aks-ado-[0-9]{1,12}$ ]]
test "$rg" = "rg-$prefix"
test "$(az group exists -n "$rg" -o tsv)" = false
test "$(az group exists -n "rg-$prefix-nodes" -o tsv)" = false
sku=Standard_D4s_v4
az vm list-skus --location "$region" --size "$sku" --resource-type virtualMachines --all -o json | jq -e --arg sku "$sku" 'any(.[]; .name == $sku and (.restrictions | length == 0))' >/dev/null
az vm list-usage --location "$region" -o json | jq -e 'any(.[]; (.name.value | ascii_downcase) == "standarddsv4family" and ((.limit | tonumber) - (.currentValue | tonumber) >= 4)) and any(.[]; (.name.value | ascii_downcase) == "cores" and ((.limit | tonumber) - (.currentValue | tonumber) >= 4))' >/dev/null
echo "Verified new AKS lab group and node group are absent; DSv4 SKU and quota preflight passed."
