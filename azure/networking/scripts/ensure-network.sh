#!/usr/bin/env bash
set -euo pipefail
export ARM_USE_OIDC=true ARM_CLIENT_ID="$servicePrincipalId" ARM_TENANT_ID="$tenantId" ARM_OIDC_TOKEN="$idToken"
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
export ARM_RESOURCE_PROVIDER_REGISTRATIONS=none TF_VAR_subscription_id="$ARM_SUBSCRIPTION_ID"
export TF_VAR_create_nat="${CREATE_NAT,,}" TF_IN_AUTOMATION=true
rg=rg-portfolio-network-lab
vnet=vnet-portfolio-lab
tf=azure/networking/terraform/lab
if [[ "$(az group exists -n "$rg" -o tsv)" == true ]]; then
  [[ "$(az group show -n "$rg" --query tags.portfolioLab -o tsv)" == true ]]
  [[ "$(az group show -n "$rg" --query tags.labType -o tsv)" == network ]]
  [[ "$(az network vnet show -g "$rg" -n "$vnet" --query 'addressSpace.addressPrefixes[0]' -o tsv)" == 10.10.0.0/16 ]]
  for entry in snet-vm:10.10.1.0/24 snet-private-endpoints:10.10.2.0/24 snet-sql-mi:10.10.3.0/24 snet-aks:10.10.16.0/20; do
    name="${entry%%:*}"; cidr="${entry#*:}"
    az network vnet subnet show -g "$rg" --vnet-name "$vnet" -n "$name" -o json |
      jq -e --arg cidr "$cidr" '(.addressPrefix == $cidr) or ((.addressPrefixes // []) | index($cidr) != null)' >/dev/null
  done
  az network private-dns link vnet show -g "$rg" -z privatelink.blob.core.windows.net -n link-portfolio-vnet >/dev/null
  if [[ "${CREATE_NAT,,}" == true ]]; then
    [[ -n "$(az network vnet subnet show -g "$rg" --vnet-name "$vnet" -n snet-vm --query natGateway.id -o tsv)" ]] || { echo 'Existing network has no NAT. Clean up lab and recreate with NAT if required.' >&2; exit 1; }
  fi
  echo 'Verified existing shared lab network; reusing it.'
  exit 0
fi
terraform -chdir="$tf" fmt -check
terraform -chdir="$tf" init -input=false
terraform -chdir="$tf" validate -no-color
terraform -chdir="$tf" plan -input=false -no-color -out=network.tfplan
if [[ "${APPLY_NETWORK,,}" == true ]]; then
  # Disposable lab only: no network update from new state; cleanup by dedicated RG.
  terraform -chdir="$tf" apply -input=false -no-color network.tfplan
else
  echo 'Network absent; planned creation only. No resources created.'
fi
