#!/usr/bin/env bash
# Hosted controller. Azure CLI must already be authenticated to the expected subscription.
set -euo pipefail
umask 077
action="${1:?register or remove}"
[[ "$action" == register || "$action" == remove ]]
: "${LAB_ID:?}" "${EXPECTED_SUBSCRIPTION_ID:?}" "${ADO_ORG_URL:?}" "${AKS_AGENT_PAT:?}"
[[ "$LAB_ID" =~ ^[0-9]{1,12}$ ]]
[[ "$ADO_ORG_URL" =~ ^https://dev\.azure\.com/[A-Za-z0-9_-]+/?$ ]]
[[ "$AKS_AGENT_PAT" =~ ^[A-Za-z0-9]+$ ]]
test "$(az account show --query id -o tsv)" = "$EXPECTED_SUBSCRIPTION_ID"
prefix="portfolio-aks-ado-$LAB_ID"
rg="rg-$prefix"
vm="vm-$prefix-agent"
pool=portfolio-aks-private
org="${ADO_ORG_URL%/}"
az group show -n "$rg" -o json | jq -e '.tags.project == "cloud-automation-portfolio" and .tags.workload == "aks" and .tags.environment == "lab" and .tags.managed_by == "terraform" and .tags.ci_owner == "azure-devops"' >/dev/null
az vm show -g "$rg" -n "$vm" -o json | jq -e --arg name "$vm" '.name == $name and .tags.project == "cloud-automation-portfolio" and .tags.workload == "aks" and .tags.environment == "lab" and .tags.ci_owner == "azure-devops"' >/dev/null

# Basic auth is supplied through stdin, not the curl process arguments or logs.
ado_get() {
  printf 'user = ":%s"\n' "$AKS_AGENT_PAT" | curl --config - --fail --silent --show-error "$1"
}
pool_id="$(ado_get "$org/_apis/distributedtask/pools?poolName=$pool&api-version=7.1" | jq -er --arg name "$pool" '[.value[] | select(.name == $name and .isHosted == false)] | if length == 1 then .[0].id else error("Expected one private pool") end')"
agents() {
  ado_get "$org/_apis/distributedtask/pools/$pool_id/agents?agentName=$vm&includeAssignedRequest=true&api-version=7.1" | jq -c --arg name "$vm" '[.value[] | select(.name == $name)]'
}

before="$(agents)"
if [[ "$action" == register ]]; then
  test "$(jq length <<<"$before")" = 0
  : "${AKS_AGENT_VERSION:?}" "${AKS_AGENT_SHA256:?}"
  [[ "$AKS_AGENT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  [[ "$AKS_AGENT_SHA256" =~ ^[[:xdigit:]]{64}$ ]]
else
  # Never interrupt a running pipeline job.
  jq -e 'length <= 1 and all(.[]; .assignedRequest == null)' <<<"$before" >/dev/null
fi

command_name="portfolio-agent-$action"
script="$(cat "$(dirname "$0")/aks-agent-vm.sh")"
# Protected parameter is not a Terraform input or a public Run Command parameter.
# Do not enable CLI debug/tracing. Remove the command resource after successful execution.
az vm run-command create -g "$rg" --vm-name "$vm" -n "$command_name" \
  --script "$script" --timeout-in-seconds 1500 --async-execution false \
  --parameters "ACTION=$action" "AGENT_NAME=$vm" "ADO_ORG_URL=$org" \
    "AGENT_VERSION=${AKS_AGENT_VERSION:-}" "AGENT_SHA256=${AKS_AGENT_SHA256:-}" \
  --protected-parameters "ADO_AGENT_PAT=$AKS_AGENT_PAT" --output none
az vm run-command show -g "$rg" --vm-name "$vm" -n "$command_name" --expand instanceView -o json |
  jq -e '.instanceView.executionState == "Succeeded" and .instanceView.exitCode == 0' >/dev/null
az vm run-command delete -g "$rg" --vm-name "$vm" -n "$command_name" --yes --output none

# A successful Run Command is not proof of online registration/deregistration.
for attempt in $(seq 1 30); do
  result="$(agents)"
  if [[ "$action" == register ]]; then
    if jq -e 'length == 1 and .[0].status == "online" and .[0].enabled == true' <<<"$result" >/dev/null; then
      echo "Verified exact agent is online in the dedicated pool."
      exit 0
    fi
  elif jq -e 'length == 0' <<<"$result" >/dev/null; then
    echo "Verified exact agent is absent from the dedicated pool."
    exit 0
  fi
  sleep 10
done
echo "Agent lifecycle verification timed out; do not proceed to Helm or resource deletion." >&2
exit 1
