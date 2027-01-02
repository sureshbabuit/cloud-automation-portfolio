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
agent_enabled="${4:-false}"
agent_enabled="${agent_enabled,,}"
[[ "$agent_enabled" == true || "$agent_enabled" == false ]]
sku=Standard_D4s_v4
az vm list-skus --location "$region" --size "$sku" --resource-type virtualMachines --all -o json | jq -e --arg sku "$sku" 'any(.[]; .name == $sku and (.restrictions | length == 0))' >/dev/null
# Query the actual agent VM family instead of assuming its quota name.
agent_family=""
total_cores=4
if [[ "$agent_enabled" == true ]]; then
  agent_sku=Standard_B2s
  agent_family="$(az vm list-skus --location "$region" --size "$agent_sku" --resource-type virtualMachines --all -o json | jq -er --arg sku "$agent_sku" '[.[] | select(.name == $sku and (.restrictions | length == 0)) | .family | ascii_downcase] | unique | if length == 1 and (.[0] | length > 0) then .[0] else error("Agent VM SKU unavailable or ambiguous") end')"
  total_cores=6
fi
# Azure CLI may return null, missing or string quota fields. Fail closed for invalid values.
usage="$(az vm list-usage --location "$region" -o json)"
declare -A required=([standarddsv4family]=4 [cores]="$total_cores")
if [[ "$agent_enabled" == true ]]; then
  required["$agent_family"]=$(( ${required[$agent_family]:-0} + 2 ))
fi
for quota in "${!required[@]}"; do
  needed="${required[$quota]}"
  if ! jq -e --arg quota "$quota" --argjson needed "$needed" '
    def number_or_null: try tonumber catch null;
    any(.[]?;
      ((.name.value // "") | ascii_downcase) == $quota
      and ((.limit | number_or_null) as $limit
        | (.currentValue | number_or_null) as $used
        | $limit != null and $used != null and $used >= 0
          and ($limit - $used >= $needed)))
  ' <<< "$usage" >/dev/null; then
    echo "AKS preflight failed: insufficient or unavailable $quota quota in $region ($needed vCPUs required)." >&2
    exit 1
  fi
done
echo "Verified new AKS lab group and node group are absent; SKU and quota preflight passed (agent enabled: $agent_enabled, total vCPUs: $total_cores)."
