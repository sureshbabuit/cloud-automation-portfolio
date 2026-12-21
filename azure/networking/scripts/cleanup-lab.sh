#!/usr/bin/env bash
set -euo pipefail
action="${1:?preview or delete}"
manifest="${2:?manifest path}"
mode="${CLEANUP_MODE:?}"
group="${CLEANUP_GROUP:-}"
allowed() {
  case "$mode" in
    vm) [[ "$1" =~ ^rg-portfolio-vm-lab(-[0-9]+)?$ ]] ;;
    storage) [[ "$1" == rg-portfolio-storage-lab ]] ;;
    master) [[ "$1" =~ ^rg-portfolio-(vm-lab(-[0-9]+)?|storage-lab|sql-lab|aks-lab|network-lab)$ ]] ;;
    *) return 1 ;;
  esac
}
snapshot() {
  local rg="$1" id tag digest
  allowed "$rg" || { echo "Out-of-scope group: $rg" >&2; return 1; }
  id="$(az group show -n "$rg" --query id -o tsv)"
  tag="$(az group show -n "$rg" --query tags.portfolioLab -o tsv)"
  [[ "$tag" == true ]] || { echo "Missing portfolioLab=true on $rg" >&2; return 1; }
  digest="$(az resource list -g "$rg" --query '[].id' -o tsv | sort | sha256sum | cut -d ' ' -f 1)"
  printf '%s\t%s\t%s\n' "$rg" "$id" "$digest"
}
if [[ "$action" == preview ]]; then
  mkdir -p "$(dirname "$manifest")"
  : > "$manifest"
  if [[ "$mode" == master ]]; then
    groups="$(az group list --query "[?tags.portfolioLab=='true'].name" -o tsv)"
    while IFS= read -r rg; do
      [[ -n "$rg" && "$rg" != rg-portfolio-network-lab ]] || continue
      if allowed "$rg"; then snapshot "$rg" >> "$manifest"; else echo "Skipping unrecognized tagged group: $rg"; fi
    done <<< "$(printf '%s\n' "$groups" | sort)"
    if grep -Fxq rg-portfolio-network-lab <<< "$groups"; then snapshot rg-portfolio-network-lab >> "$manifest"; fi
  else
    snapshot "$group" >> "$manifest"
  fi
  echo "Approved scope candidate manifest:"
  cat "$manifest"
  while IFS=$'\t' read -r rg id digest; do
    [[ -n "$rg" ]] || continue
    az resource list -g "$rg" --query '[].{name:name,type:type}' -o table
  done < "$manifest"
elif [[ "$action" == delete ]]; then
  [[ -f "$manifest" ]]
  if [[ ! -s "$manifest" ]]; then echo 'No lab resource groups to clean up.'; exit 0; fi
  # Verify every target before performing any destructive action.
  while IFS=$'\t' read -r rg id digest; do
    [[ -n "$rg" && -n "$id" && -n "$digest" ]]
    [[ "$(snapshot "$rg")" == "$(printf '%s\t%s\t%s' "$rg" "$id" "$digest")" ]] || { echo "Inventory changed; fresh approval required." >&2; exit 1; }
  done < "$manifest"
  if [[ "$mode" != master ]]; then
    [[ "$(wc -l < "$manifest")" -eq 1 ]]
    [[ "$(cut -f 1 "$manifest")" == "$group" ]]
  fi
  while IFS=$'\t' read -r rg id digest; do
    # Prevent deleting the shared network while a known lab workload group still exists.
    if [[ "$rg" == rg-portfolio-network-lab ]]; then
      groups="$(az group list --query '[].name' -o tsv)"
      while IFS= read -r existing; do
        if [[ "$existing" != "$rg" ]] && allowed "$existing"; then
          echo "Workload group remains: $existing; refusing network cleanup" >&2; exit 1
        fi
      done <<< "$groups"
    fi
    [[ "$(snapshot "$rg")" == "$(printf '%s\t%s\t%s' "$rg" "$id" "$digest")" ]] || { echo "Inventory changed; fresh approval required." >&2; exit 1; }
    az group delete --name "$rg" --yes
    [[ "$(az group exists -n "$rg" -o tsv)" == false ]]
    echo "Deleted $rg"
  done < "$manifest"
else
  echo 'Invalid cleanup action' >&2; exit 1
fi
