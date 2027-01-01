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
# Azure CLI may return null, missing or string quota fields. Fail closed for invalid values.
usage="$(az vm list-usage --location "$region" -o json)"
for quota in standarddsv4family cores; do
  if ! jq -e --arg quota "$quota" '
    def number_or_null: try tonumber catch null;
    any(.[]?;
      ((.name.value // "") | ascii_downcase) == $quota
      and ((.limit | number_or_null) as $limit
        | (.currentValue | number_or_null) as $used
        | $limit != null and $used != null and $used >= 0
          and ($limit - $used >= 4)))
  ' <<< "$usage" >/dev/null; then
    echo "AKS preflight failed: insufficient or unavailable $quota quota in $region (4 vCPUs required)." >&2
    exit 1
  fi
done
echo "Verified new AKS lab group and node group are absent; DSv4 SKU and quota preflight passed."
