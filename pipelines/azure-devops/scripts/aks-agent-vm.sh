#!/usr/bin/env bash
# Executed as root using Azure Managed Run Command; no PAT in Terraform or cloud-init.
set -euo pipefail
umask 077
: "${ACTION:?}" "${AGENT_NAME:?}" "${ADO_ORG_URL:?}" "${ADO_AGENT_PAT:?}"
[[ "$AGENT_NAME" =~ ^vm-portfolio-aks-ado-[0-9]{1,12}-agent$ ]]
[[ "$ADO_ORG_URL" =~ ^https://dev\.azure\.com/[A-Za-z0-9_-]+/?$ ]]
[[ "$ACTION" == register || "$ACTION" == remove ]]
agent_dir=/opt/portfolio-aks-agent
agent_user=azpagent
pool=portfolio-aks-private
pat="$ADO_AGENT_PAT"
unset ADO_AGENT_PAT
export DEBIAN_FRONTEND=noninteractive

if [[ "$ACTION" == register ]]; then
  : "${AGENT_VERSION:?}" "${AGENT_SHA256:?}"
  [[ "$AGENT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
  [[ "$AGENT_SHA256" =~ ^[[:xdigit:]]{64}$ ]]
  # Never replace an existing registration or install into an existing directory.
  test ! -e "$agent_dir"
  apt-get update -qq
  apt-get install -y -qq curl ca-certificates jq
  curl --fail --silent --show-error --location https://aka.ms/InstallAzureCLIDeb | bash >/dev/null
  command -v az >/dev/null
  id "$agent_user" >/dev/null 2>&1 || useradd --system --create-home --shell /bin/bash "$agent_user"
  install -d -m 0750 -o "$agent_user" -g "$agent_user" "$agent_dir"
  archive="$(mktemp)"
  trap 'rm -f "$archive"' EXIT
  curl --fail --silent --show-error --location \
    "https://download.agent.dev.azure.com/agent/$AGENT_VERSION/vsts-agent-linux-x64-$AGENT_VERSION.tar.gz" -o "$archive"
  printf '%s  %s\n' "$AGENT_SHA256" "$archive" | sha256sum --check --status
  tar -xzf "$archive" -C "$agent_dir" --no-same-owner
  chown -R "$agent_user:$agent_user" "$agent_dir"
  cd "$agent_dir"
  ./bin/installdependencies.sh >/dev/null
  # Use the ephemeral environment input, not a command-line token or persistent service environment.
  export VSTS_AGENT_INPUT_TOKEN="$pat"
  runuser -u "$agent_user" -- ./config.sh --unattended --url "$ADO_ORG_URL" \
    --auth pat --pool "$pool" --agent "$AGENT_NAME" --work _work >/dev/null
  unset VSTS_AGENT_INPUT_TOKEN pat
  ./svc.sh install "$agent_user" >/dev/null
  ./svc.sh start >/dev/null
  echo "Agent service installed and started."
else
  # Refuse to remove registrations from any other VM or pool.
  if [[ ! -d "$agent_dir" ]]; then
    echo "No local agent directory; controller must verify no pool record."
    exit 0
  fi
  cd "$agent_dir"
  if [[ -f .agent ]]; then
    jq -e --arg name "$AGENT_NAME" '.agentName == $name and .poolName == "portfolio-aks-private"' .agent >/dev/null
    if [[ -f .service ]]; then
      ./svc.sh stop >/dev/null
      ./svc.sh uninstall >/dev/null
    fi
    export VSTS_AGENT_INPUT_TOKEN="$pat"
    runuser -u "$agent_user" -- ./config.sh remove --unattended --auth pat >/dev/null
    unset VSTS_AGENT_INPUT_TOKEN pat
    test ! -f .agent
  fi
  echo "Local agent deregistration complete."
fi
