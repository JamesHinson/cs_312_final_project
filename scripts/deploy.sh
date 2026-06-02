#!/usr/bin/env bash
# deploy.sh
# Full pipeline: provision with Terraform, configure with Ansible.
# Usage: ./scripts/deploy.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform"
ANSIBLE_DIR="${REPO_ROOT}/ansible"
SSH_KEY="${SSH_KEY_PATH:-$HOME/.ssh/minecraft_key}"

# ─── Preflight Checks ─────────────────────────────────────────────────────────

for cmd in terraform ansible-playbook aws; do
  if ! command -v "${cmd}" &>/dev/null; then
    echo "[!] Required command not found: ${cmd}"
    exit 1
  fi
done

if [[ ! -f "${SSH_KEY}" ]]; then
  echo "[!] SSH private key not found at ${SSH_KEY}."
  echo "    Generate one with: ssh-keygen -t ed25519 -f ~/.ssh/minecraft_key"
  exit 1
fi

# ─── Stage 1: Terraform ───────────────────────────────────────────────────────

echo ""
echo "═══════════════════════════════════════════"
echo " Stage 1: Provisioning infrastructure"
echo "═══════════════════════════════════════════"

cd "${TF_DIR}"

if [[ ! -f "terraform.tfvars" ]]; then
  echo "[!] terraform/terraform.tfvars not found."
  echo "    Copy terraform/terraform.tfvars.example and fill in your values."
  exit 1
fi

terraform init -input=false
terraform validate
terraform plan -input=false -out=tfplan
terraform apply -input=false tfplan

INSTANCE_IP=$(terraform output -raw instance_public_ip)
echo "[+] Instance IP: ${INSTANCE_IP}"

# ─── Stage 2: Wait for SSH ────────────────────────────────────────────────────

echo ""
echo "═══════════════════════════════════════════"
echo " Stage 2: Waiting for SSH to become available"
echo "═══════════════════════════════════════════"

echo "[*] Waiting for SSH on ${INSTANCE_IP}:22..."
for i in $(seq 1 30); do
  if ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 \
       -i "${SSH_KEY}" "ubuntu@${INSTANCE_IP}" "exit" 2>/dev/null; then
    echo "[+] SSH is available."
    break
  fi
  echo "    Attempt ${i}/30 - not ready yet, retrying in 10s..."
  sleep 10
done

# ─── Stage 3: Generate Ansible Inventory ──────────────────────────────────────

echo ""
echo "═══════════════════════════════════════════"
echo " Stage 3: Generating Ansible inventory"
echo "═══════════════════════════════════════════"

cd "${REPO_ROOT}"
bash "${SCRIPT_DIR}/generate_inventory.sh"

# ─── Stage 4: Ansible ─────────────────────────────────────────────────────────

echo ""
echo "═══════════════════════════════════════════"
echo " Stage 4: Configuring server with Ansible"
echo "═══════════════════════════════════════════"

ansible-playbook \
  -i "${ANSIBLE_DIR}/inventory/hosts.ini" \
  "${ANSIBLE_DIR}/playbook.yml" \
  --private-key="${SSH_KEY}"

# ─── Stage 5: Verify ──────────────────────────────────────────────────────────

echo ""
echo "═══════════════════════════════════════════"
echo " Stage 5: Verifying Minecraft server"
echo "═══════════════════════════════════════════"

echo "[*] Waiting 30s for Minecraft to finish starting up..."
sleep 30

echo "[*] Running nmap probe..."
nmap -sV -Pn -p T:25565 "${INSTANCE_IP}"

echo ""
echo "[+] Done! Connect to your Minecraft server at: ${INSTANCE_IP}:25565"
echo "[+] nmap command: nmap -sV -Pn -p T:25565 ${INSTANCE_IP}"
