#!/usr/bin/env bash
# Run only on the dedicated lab's private agent using the Helm WIF service connection.
set -euo pipefail
umask 077
action="${1:?deploy, rollback or uninstall}"
[[ "$action" == deploy || "$action" == rollback || "$action" == uninstall ]]
: "${LAB_ID:?}" "${EXPECTED_SUBSCRIPTION_ID:?}" "${AGENT_NAME:?}"
[[ "$LAB_ID" =~ ^[0-9]{1,12}$ ]]
prefix="portfolio-aks-ado-$LAB_ID"
rg="rg-$prefix"
cluster="aks-$prefix"
namespace=portfolio-apps
release=portfolio-nginx
test "$AGENT_NAME" = "vm-$prefix-agent"
test "$(az account show --query id -o tsv)" = "$EXPECTED_SUBSCRIPTION_ID"
metadata="$(az aks show -g "$rg" -n "$cluster" -o json)"
jq -e --arg name "$cluster" --arg nodes "rg-$prefix-nodes" \
  '.name == $name and .nodeResourceGroup == $nodes and .apiServerAccessProfile.enablePrivateCluster == true and .disableLocalAccounts == true and .tags.project == "cloud-automation-portfolio" and .tags.workload == "aks" and .tags.ci_owner == "azure-devops"' <<<"$metadata" >/dev/null
version="$(jq -er '.currentKubernetesVersion // .kubernetesVersion' <<<"$metadata")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export KUBECONFIG="$tmp/kubeconfig"
export PATH="$tmp:$PATH"
az aks install-cli --client-version "v$version" --install-location "$tmp/kubectl" --kubelogin-install-location "$tmp/kubelogin" >/dev/null
az aks get-credentials --resource-group "$rg" --name "$cluster" --file "$KUBECONFIG" --format exec --overwrite-existing >/dev/null
kubelogin convert-kubeconfig -l azurecli
# Namespace must already be bootstrapped by its administrator. No admin kubeconfig or cluster-wide grant.
kubectl auth can-i list secrets --namespace "$namespace" | grep -qx yes
case "$action" in
  deploy)
    : "${CHART_ARTIFACT:?}"
    (cd "$CHART_ARTIFACT" && sha256sum --check SHA256SUMS)
    shopt -s nullglob
    charts=("$CHART_ARTIFACT"/*.tgz)
    test "${#charts[@]}" = 1
    helm upgrade --install "$release" "${charts[0]}" --namespace "$namespace" --wait --atomic --timeout 5m
    helm status "$release" --namespace "$namespace"
    ;;
  rollback)
    [[ "${ROLLBACK_REVISION:-}" =~ ^[1-9][0-9]{0,5}$ ]]
    helm rollback "$release" "$ROLLBACK_REVISION" --namespace "$namespace" --wait --cleanup-on-fail --timeout 5m
    helm status "$release" --namespace "$namespace"
    ;;
  uninstall)
    helm uninstall "$release" --namespace "$namespace" --ignore-not-found --wait --timeout 5m
    helm list --all --namespace "$namespace" --filter '^portfolio-nginx$' --output json | jq -e 'length == 0' >/dev/null
    echo "Verified Helm release absent."
    ;;
esac
