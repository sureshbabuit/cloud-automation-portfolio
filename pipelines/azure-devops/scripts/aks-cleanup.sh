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
rg="rg-$prefix"
nodes="$rg-nodes"
cluster="aks-$prefix"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

az group show -n "$rg" -o json > "$tmp/group.json"
jq -e '.tags.project == "cloud-automation-portfolio" and .tags.workload == "aks" and .tags.environment == "lab" and .tags.managed_by == "terraform" and .tags.ci_owner == "azure-devops"' "$tmp/group.json" >/dev/null
az resource list -g "$rg" -o json > "$tmp/parent.json"
jq -e --arg c "$cluster" --arg v "vnet-$prefix" --arg i "id-$prefix" '
  all(.[]; (.type | ascii_downcase) as $t |
    if $t == "microsoft.containerservice/managedclusters" then .name == $c
    elif $t == "microsoft.network/virtualnetworks" then .name == $v
    elif $t == "microsoft.network/virtualnetworks/subnets" then .name == ($v + "/snet-aks-nodes")
    elif $t == "microsoft.managedidentity/userassignedidentities" then .name == $i
    else false end)
' "$tmp/parent.json" >/dev/null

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

# Inventory must remain identical between review and deletion.
jq -n --arg subscription "$sub" --arg rg "$rg" --arg nodes "$nodes" --slurpfile parent "$tmp/parent.json" --slurpfile dependent "$tmp/nodes.json" --slurpfile clusters "$tmp/clusters.json" '
  {subscription:$subscription, resourceGroup:$rg, nodeResourceGroup:$nodes, clusterIds:($clusters[0]|map(.id)|sort), resources:(($parent[0]+$dependent[0])|map({id,type,name})|sort_by(.id))}
' > "$snapshot"
cat "$snapshot"

if [ "$action" = delete ]; then
  approved="${3:?approved inventory required}"
  diff -u "$approved" "$snapshot"
  if [ "$has_cluster" = 1 ]; then
    az aks delete -g "$rg" -n "$cluster" --yes
    test "$(az aks list -g "$rg" --query 'length(@)' -o tsv)" = 0
  fi
  # AKS normally removes its managed node group. Never force-delete an orphan.
  test "$(az group exists -n "$nodes" -o tsv)" = false
  az group delete -n "$rg" --yes
  test "$(az group exists -n "$rg" -o tsv)" = false
  echo "Verified both AKS lab resource groups are absent."
fi
