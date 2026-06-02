#!/usr/bin/env bash
# generate_inventory.sh
# Reads Terraform output and writes the Ansible inventory file.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
INVENTORY_FILE="${REPO_ROOT}/ansible/inventory/hosts.ini"
TF_DIR="${REPO_ROOT}/terraform"
SSH_KEY="${SSH_KEY_PATH:-$HOME/.ssh/minecraft_key}"

echo "[*] Reading Terraform outputs..."
INSTANCE_IP=$(terraform -chdir="${TF_DIR}" output -raw instance_public_ip)

if [[ -z "${INSTANCE_IP}" ]]; then
  echo "[!] Could not read instance_public_ip from Terraform outputs. Did you run terraform apply?"
  exit 1
fi

echo "[*] Writing inventory to ${INVENTORY_FILE}..."
cat > "${INVENTORY_FILE}" <<EOF
[minecraft]
${INSTANCE_IP} ansible_user=ubuntu ansible_ssh_private_key_file=${SSH_KEY} ansible_ssh_common_args='-o StrictHostKeyChecking=no'
EOF

echo "[+] Inventory written:"
cat "${INVENTORY_FILE}"
