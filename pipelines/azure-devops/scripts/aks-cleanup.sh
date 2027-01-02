#!/usr/bin/env bash
# Guarded cleanup for Azure DevOps AKS labs only.
set -euo pipefail

action="${1:?preview or delete required}"
snapshot="${2:?inventory output required}"
[[ "$action" == preview || "$action" == delete ]]
[[ "${LAB_ID:-}" =~ ^[0-9]{1,12}$ ]]
sub="$(az account show --query id -o tsv)"
test -n "${EXPECTED_SUBSCRIPTION_ID:-}"
test "$sub" = "$EXPECTED_SUBSCRIPTION_ID"

prefix="portfolio-aks-ado-$LAB_ID"
layout="${LAB_LAYOUT:-fixed}"
region="${LAB_LOCATION:-uksouth}"
[[ "$layout" == fixed || "$layout" == legacy ]]
[[ "$region" == uksouth || "$region" == ukwest ]]
rg="rg-$prefix"
managed_by=terraform
if [[ "$layout" == fixed ]]; then
  rg="rg-portfolio-aks-ado-$region"
  managed_by=bootstrap
fi
nodes="rg-$prefix-nodes"
cluster="aks-$prefix"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

az group show -n "$rg" -o json > "$tmp/group.json"
jq -e --arg managed "$managed_by" --arg region "$region" '.location == $region and .tags.project == "cloud-automation-portfolio" and .tags.workload == "aks" and .tags.environment == "lab" and .tags.managed_by == $managed and .tags.ci_owner == "azure-devops"' "$tmp/group.json" >/dev/null
az resource list -g "$rg" -o json > "$tmp/parent.json"
jq -e --arg c "$cluster" --arg v "vnet-$prefix" --arg i "id-$prefix" --arg p "$prefix" --arg layout "$layout" '
  all(.[]; (.type | ascii_downcase) as $t |
    if $t == "microsoft.containerservice/managedclusters" then .name == $c
    elif $t == "microsoft.network/virtualnetworks" then .name == $v
    elif $t == "microsoft.network/virtualnetworks/subnets" then .name == ($v + "/snet-aks-nodes") or ($layout == "legacy" and .name == ($v + "/snet-aks-agent"))
    elif $t == "microsoft.managedidentity/userassignedidentities" then .name == $i
    elif $layout == "legacy" then
      if $t == "microsoft.compute/virtualmachines" then .name == ("vm-" + $p + "-agent")
      elif $t == "microsoft.compute/disks" then .name == ("osdisk-" + $p + "-agent")
      elif $t == "microsoft.network/networksecuritygroups" then .name == ("nsg-" + $p + "-agent")
      elif $t == "microsoft.network/networkinterfaces" then .name == ("nic-" + $p + "-agent")
      elif $t == "microsoft.network/publicipaddresses" then .name == ("pip-" + $p + "-agent-egress")
      elif $t == "microsoft.network/natgateways" then .name == ("nat-" + $p + "-agent")
      else false end
    else false end)
' "$tmp/parent.json" >/dev/null

# Agent-enabled labs require Helm uninstall and pool deregistration before RG deletion.
# Never delete agent resources before verified Helm uninstall and pool deregistration.
agent_present=false
if [[ "$layout" == legacy ]]; then
  if jq -e --arg p "$prefix" 'any(.[]; .name == ("vm-" + $p + "-agent") or .name == ("osdisk-" + $p + "-agent") or .name == ("nsg-" + $p + "-agent") or .name == ("nic-" + $p + "-agent") or .name == ("pip-" + $p + "-agent-egress") or .name == ("nat-" + $p + "-agent") or .name == ("vnet-" + $p + "/snet-aks-agent"))' "$tmp/parent.json" >/dev/null; then
    agent_present=true
  fi
  if jq -e --arg v "vnet-$prefix" 'any(.[]; .name == $v and (.type | ascii_downcase) == "microsoft.network/virtualnetworks")' "$tmp/parent.json" >/dev/null; then
    az network vnet subnet list -g "$rg" --vnet-name "vnet-$prefix" -o json > "$tmp/legacy-subnets.json"
    jq -e 'all(.[]; .name == "snet-aks-nodes" or .name == "snet-aks-agent")' "$tmp/legacy-subnets.json" >/dev/null
    if jq -e 'any(.[]; .name == "snet-aks-agent")' "$tmp/legacy-subnets.json" >/dev/null; then
      agent_present=true
    fi
  fi
fi

az aks list -g "$rg" -o json > "$tmp/clusters.json"
jq -e --arg name "$cluster" --arg nodes "$nodes" 'length <= 1 and all(.[]; .name == $name and (.nodeResourceGroup | ascii_downcase) == ($nodes | ascii_downcase) and .tags.ci_owner == "azure-devops" and .tags.workload == "aks")' "$tmp/clusters.json" >/dev/null
has_cluster="$(jq 'length' "$tmp/clusters.json")"
echo '[]' > "$tmp/nodes.json"
if [ "$(az group exists -n "$nodes" -o tsv)" = true ]; then
  # Refuse orphan node groups: never infer AKS ownership from a name alone.
  test "$has_cluster" = 1
  az resource list -g "$nodes" -o json > "$tmp/nodes.json"
  jq -e '
    ["microsoft.compute/virtualmachinescalesets","microsoft.compute/virtualmachines","microsoft.compute/disks","microsoft.network/loadbalancers","microsoft.network/publicipaddresses","microsoft.network/networksecuritygroups","microsoft.network/networkinterfaces","microsoft.network/routetables","microsoft.network/privateendpoints","microsoft.network/privatednszones","microsoft.network/privatednszones/virtualnetworklinks","microsoft.managedidentity/userassignedidentities"] as $allowed |
    all(.[]; (.type | ascii_downcase) as $t | $allowed | index($t) != null)
  ' "$tmp/nodes.json" >/dev/null
fi

# Identify only the exact subnet assignment for this deployment's identity.
# Do not enumerate or remove inherited bootstrap permissions.
echo '[]' > "$tmp/roles.json"
if [[ "$layout" == fixed ]]; then
  identity_id="$(jq -r --arg name "id-$prefix" '.[] | select(.name == $name and (.type | ascii_downcase) == "microsoft.managedidentity/userassignedidentities") | .id' "$tmp/parent.json")"
  vnet_id="$(jq -r --arg name "vnet-$prefix" '.[] | select(.name == $name and (.type | ascii_downcase) == "microsoft.network/virtualnetworks") | .id' "$tmp/parent.json")"
  if [[ -n "$vnet_id" ]]; then
    subnet_id="$vnet_id/subnets/snet-aks-nodes"
    az network vnet subnet list -g "$rg" --vnet-name "vnet-$prefix" -o json > "$tmp/subnets.json"
    jq -e 'all(.[]; .name == "snet-aks-nodes")' "$tmp/subnets.json" >/dev/null
    if [[ "$(jq 'length' "$tmp/subnets.json")" != 0 ]]; then
      az role assignment list --scope "$subnet_id" --all -o json | jq --arg scope "$subnet_id" '[.[] | select((.scope | ascii_downcase) == ($scope | ascii_downcase)) | {id,scope,principalId,roleDefinitionName}] | sort_by(.id)' > "$tmp/roles.json"
      if [[ -n "$identity_id" ]]; then
        principal="$(az identity show --ids "$identity_id" --query principalId -o tsv)"
        jq -e --arg principal "$principal" 'all(.[]; .principalId == $principal and .roleDefinitionName == "Network Contributor")' "$tmp/roles.json" >/dev/null
      else
        test "$(jq 'length' "$tmp/roles.json")" = 0
      fi
    fi
  fi
fi

# Inventory must remain identical between review and deletion.
jq -n --arg subscription "$sub" --arg rg "$rg" --arg nodes "$nodes" --slurpfile parent "$tmp/parent.json" --slurpfile dependent "$tmp/nodes.json" --slurpfile clusters "$tmp/clusters.json" --slurpfile roles "$tmp/roles.json" --arg layout "$layout" --argjson agentPresent "$agent_present" '
  {agentResourcesPresent:$agentPresent,subscription:$subscription, layout:$layout, subnetRoleAssignments:$roles[0], resourceGroup:$rg, nodeResourceGroup:$nodes, clusterIds:($clusters[0]|map(.id)|sort), resources:(($parent[0]+$dependent[0])|map({id,type,name})|sort_by(.id))}
' > "$snapshot"
cat "$snapshot"

if [ "$action" = delete ]; then
  approved="${3:?approved inventory required}"
  diff -u "$approved" "$snapshot"
  if [[ "$agent_present" == true ]]; then
    [[ "${HELM_UNINSTALL_VERIFIED:-false}" == true ]] || {
      echo "Agent-enabled deletion blocked: Helm uninstall has not been verified." >&2
      exit 1
    }
    bash "$(dirname "$0")/aks-agent-lifecycle.sh" remove
    # Recheck inventory after managed Run Command is removed. All original resources must still match.
    bash "$0" preview "$tmp/post-agent.json"
    diff -u "$approved" "$tmp/post-agent.json"
  fi
  if [ "$has_cluster" = 1 ]; then
    az aks delete -g "$rg" -n "$cluster" --yes
    test "$(az aks list -g "$rg" --query 'length(@)' -o tsv)" = 0
  fi
  # AKS normally removes its managed node group. Never force-delete an orphan.
  test "$(az group exists -n "$nodes" -o tsv)" = false
  if [[ "$layout" == legacy ]]; then
    az group delete -n "$rg" --yes
    test "$(az group exists -n "$rg" -o tsv)" = false
    echo "Verified both legacy AKS lab resource groups are absent."
  else
    # Remove only approved direct role assignments, then networking and identity.
    while IFS= read -r role_id; do
      az role assignment delete --ids "$role_id"
    done < <(jq -r '.[].id' "$tmp/roles.json")
    if [[ -n "$vnet_id" ]]; then
      az network vnet delete -g "$rg" -n "vnet-$prefix"
    fi
    if [[ -n "$identity_id" ]]; then
      az identity delete --ids "$identity_id"
    fi
    test "$(az resource list -g "$rg" --query 'length(@)' -o tsv)" = 0
    test "$(az group exists -n "$rg" -o tsv)" = true
    echo "Verified AKS resources absent; bootstrap group and its permissions retained."
  fi
fi
