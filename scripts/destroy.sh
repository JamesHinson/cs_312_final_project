#!/usr/bin/env bash
# destroy.sh
# Tears down all AWS resources created by Terraform.
# Usage: ./scripts/destroy.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$(cd "${SCRIPT_DIR}/../terraform" && pwd)"

echo "[!] This will DESTROY all Minecraft server infrastructure."
read -r -p "    Are you sure? Type 'yes' to continue: " CONFIRM

if [[ "${CONFIRM}" != "yes" ]]; then
  echo "[*] Aborted."
  exit 0
fi

cd "${TF_DIR}"
terraform destroy -auto-approve

echo "[+] All resources destroyed."
