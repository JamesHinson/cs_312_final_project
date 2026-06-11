# Minecraft Server on AWS — Automated Deployment

Automated provisioning and configuration of a Minecraft Java Edition server on AWS EC2, using **Terraform** for infrastructure and **Ansible** for server configuration. A **GitHub Actions** workflow runs the full pipeline on every push to `main`.

---

## Table of Contents

1. [Background](#background)
2. [Architecture](#architecture)
3. [Requirements](#requirements)
4. [Repository Structure](#repository-structure)
5. [Setup](#setup)
6. [Running the Pipeline](#running-the-pipeline)
7. [Connecting to the Server](#connecting-to-the-server)
8. [GitHub Actions (CI/CD)](#github-actions-cicd)
9. [Teardown](#teardown)
10. [Resources & Sources](#resources--sources)

---

## Background

### What We Are Building

A fully automated pipeline that:

1. Provisions an AWS VPC, public subnet, internet gateway, security group, EC2 instance (Ubuntu 24.04 LTS), and an Elastic IP using Terraform.
2. Configures the EC2 instance — installing Java 21, downloading the Minecraft server JAR, and registering a systemd service — using Ansible.
3. Ensures the Minecraft server starts on boot and shuts down gracefully when the instance is stopped.
4. Verifies the running server with `nmap`.

### How We Do It

| Tool | Role |
|---|---|
| **Terraform** | Declarative infrastructure provisioning (VPC, EC2, security groups, EIP) |
| **Ansible** | Idempotent server configuration (Java, Minecraft, systemd) |
| **GitHub Actions** | CI/CD pipeline triggered on push to `main` |
| **AWS CLI** | Credential sourcing; Terraform uses its configuration |
| **systemd** | Service management — auto-start on boot, graceful stop |

The pipeline never touches the AWS Management Console during a run. Credentials from the Learner Lab are loaded once at setup time via the AWS CLI or GitHub Secrets.

### On Graceful Shutdown

The previous sysadmin's server did not shut down properly. This implementation fixes that by configuring `KillSignal=SIGTERM` and `TimeoutStopSec=60` in the systemd unit, giving the Minecraft process time to save world data before the OS terminates it. `KillMode=process` ensures only the JVM receives the signal, not its child threads prematurely.

---

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│  AWS Region (us-east-1)                                 │
│                                                         │
│  ┌─────────────────────────────────────────────────┐    │
│  │  VPC  10.0.0.0/16                               │    │
│  │                                                 │    │
│  │  ┌───────────────────────────────────────────┐  │    │
│  │  │  Public Subnet  10.0.1.0/24               │  │    │
│  │  │                                           │  │    │
│  │  │  ┌─────────────────────────────────────┐  │  │    │
│  │  │  │  EC2 t3.small (Ubuntu 24.04 LTS)    │  │  │    │
│  │  │  │  Elastic IP ──► :25565 (Minecraft)  │  │  │    │
│  │  │  │                 :22    (SSH)        │  │  │    │
│  │  │  └─────────────────────────────────────┘  │  │    │
│  │  └───────────────────────────────────────────┘  │    │
│  │               │                                 │    │
│  │  Internet Gateway                               │    │
│  └─────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────┘

Pipeline Stages:
  [1] terraform init / plan / apply  ->  Provision VPC, EC2, EIP
  [2] Wait for SSH                   ->  Poll until instance is reachable
  [3] generate_inventory.sh          ->  Write Ansible hosts.ini from TF output
  [4] ansible-playbook               ->  Install Java 21, deploy MC server + systemd
  [5] nmap -sV -Pn -p T:25565 <ip>   ->  Verify server is listening
```

---

## Requirements

### Tools

| Tool | Version Tested | Install |
|---|---|---|
| [Terraform](https://developer.hashicorp.com/terraform/install) | >= 1.6.0 | `brew install terraform` / official installer |
| [Ansible](https://docs.ansible.com/ansible/latest/installation_guide/) | >= 2.15 | `pip install ansible` |
| [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) | v2 | Official installer |
| [nmap](https://nmap.org/download.html) | any recent | `brew install nmap` / `apt install nmap` |
| Python | >= 3.10 | Required by Ansible |

### AWS Credentials

This project is designed for the **AWS Academy Learner Lab**. Retrieve your temporary credentials from the Learner Lab module:

1. Open the Learner Lab and click **AWS Details**.
2. Copy the three credential values (`aws_access_key_id`, `aws_secret_access_key`, `aws_session_token`).
3. Paste them into `~/.aws/credentials`:

```ini
[default]
aws_access_key_id     = ASIA...
aws_secret_access_key = ...
aws_session_token     = ...
```

Or export them as environment variables:

```bash
export AWS_ACCESS_KEY_ID=ASIA...
export AWS_SECRET_ACCESS_KEY=...
export AWS_SESSION_TOKEN=...
export AWS_DEFAULT_REGION=us-east-1
```

> **Note:** Learner Lab credentials expire after a few hours. Refresh them before running the pipeline.

### SSH Key Pair

Generate a dedicated key pair for this project:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/minecraft_key -N ""
```

The public key (`~/.ssh/minecraft_key.pub`) is uploaded to AWS by Terraform. The private key (`~/.ssh/minecraft_key`) is used by Ansible to connect.

### Configuration

Copy the Terraform variables example and fill in your values:

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

Edit `terraform/terraform.tfvars`:

```hcl
aws_region        = "us-east-1"
project_name      = "minecraft"
instance_type     = "t3.small"
public_key_path   = "~/.ssh/minecraft_key.pub"
ssh_allowed_cidr  = "YOUR_IP/32"   # Find yours: curl ifconfig.me or ip a
minecraft_version = "1.21.4"
```

> `terraform.tfvars` is listed in `.gitignore` and must never be committed.

---

## Repository Structure

```
minecraft-server/
├── .github/
│   └── workflows/
│       └── deploy.yml          # GitHub Actions CI/CD pipeline
├── ansible/
│   ├── inventory/
│   │   └── hosts.ini.example   # Inventory template (hosts.ini generated at runtime)
│   ├── playbook.yml            # Top-level playbook
│   └── roles/
│       └── minecraft/
│           ├── handlers/
│           │   └── main.yml    # systemd reload/restart handlers
│           ├── tasks/
│           │   └── main.yml    # All configuration tasks
│           └── templates/
│               ├── minecraft.service.j2  # systemd unit template
│               └── server.properties.j2  # Minecraft config template
├── scripts/
│   ├── deploy.sh               # Full pipeline orchestrator
│   ├── destroy.sh              # Teardown all AWS resources
│   └── generate_inventory.sh   # Writes ansible/inventory/hosts.ini from TF output
├── terraform/
│   ├── main.tf                 # VPC, subnet, IGW, SG, EC2, EIP
│   ├── outputs.tf              # Public IP, nmap command
│   ├── variables.tf            # Input variable declarations
│   └── terraform.tfvars.example
├── .gitignore
└── README.md
```

---

## Setup

### 1. Clone the Repository

```bash
git clone https://github.com/JamesHinson/cs_312_final_project.git
cd cs_312_final_project
```

### 2. Generate SSH Keys

```bash
ssh-keygen -t ed25519 -f ~/.ssh/minecraft_key -N ""
```

### 3. Configure AWS Credentials

Paste your Learner Lab credentials into `~/.aws/credentials` as shown in the [Requirements](#requirements) section.

### 4. Configure Terraform Variables

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
# Edit terraform/terraform.tfvars with your values
```

---

## Running the Pipeline

The `deploy.sh` script runs all stages in sequence.

```bash
bash scripts/deploy.sh
```

This script:

1. Validates that required tools (`terraform`, `ansible-playbook`, `aws`, `nmap`) are installed.
2. Runs `terraform init`, `terraform plan`, and `terraform apply` to provision the AWS infrastructure.
3. Polls SSH until the EC2 instance is reachable (up to 5 minutes).
4. Calls `scripts/generate_inventory.sh` to write `ansible/inventory/hosts.ini` with the live instance IP.
5. Runs `ansible-playbook` to install Java 21, download the Minecraft server JAR, write `eula.txt`, deploy `server.properties`, install and enable the systemd service, and start the server.
6. Waits 30 seconds for the Minecraft process to initialize, then runs `nmap` to confirm the server is listening on port 25565.

### Running Stages Individually

If you need to re-run a specific stage:

```bash
# Provision only
cd terraform
terraform init
terraform apply

# Regenerate inventory only
bash scripts/generate_inventory.sh

# Configure only (after inventory exists)
ansible-playbook \
  -i ansible/inventory/hosts.ini \
  ansible/playbook.yml \
  --private-key=~/.ssh/minecraft_key
```

### Expected Output

After a successful run, Terraform prints:

```
Outputs:
  instance_public_ip        = "54.x.x.x"
  minecraft_connect_address = "54.x.x.x:25565"
  nmap_command              = "nmap -sV -Pn -p T:25565 54.x.x.x"
```

And `nmap` returns something like:

```
PORT      STATE SERVICE   VERSION
25565/tcp open  minecraft Minecraft 1.21.4 (Protocol: 767, ...)
```

---

## Connecting to the Server

Once the pipeline completes, get the public IP:

```bash
terraform -chdir=terraform output instance_public_ip
```

**Verify with nmap:**

```bash
nmap -sV -Pn -p T:25565 <instance_public_ip>
```

**Connect with Minecraft client:**

1. Open Minecraft Java Edition.
2. Go to **Multiplayer** > **Add Server**.
3. Enter `<instance_public_ip>:25565` as the server address.
4. Click **Done**, then **Join Server**.

---

## GitHub Actions (CI/CD)

The workflow at `.github/workflows/deploy.yml` runs the full pipeline automatically on every push to `main`.

### Required Secrets

Configure the following secrets in your repository under **Settings > Secrets and Variables > Actions**:

| Secret | Description |
|---|---|
| `AWS_ACCESS_KEY_ID` | From Learner Lab credentials |
| `AWS_SECRET_ACCESS_KEY` | From Learner Lab credentials |
| `AWS_SESSION_TOKEN` | From Learner Lab credentials |
| `AWS_REGION` | e.g. `us-east-1` |
| `SSH_PRIVATE_KEY` | Contents of `~/.ssh/minecraft_key` |
| `SSH_PUBLIC_KEY` | Contents of `~/.ssh/minecraft_key.pub` |

To add a secret:

```
Repository > Settings > Secrets and variables > Actions > New repository secret
```

### Triggering a Run

Push any change to `main`:

```bash
git add .
git commit -m "deploy: trigger pipeline"
git push origin main
```

Or trigger manually from the **Actions** tab using **Run workflow**.

> **Learner Lab note:** Session tokens expire. Update the three AWS secrets in GitHub before triggering a pipeline run.

---

## Teardown

To destroy all provisioned AWS resources:

```bash
bash scripts/destroy.sh
```

This runs `terraform destroy` and permanently removes the EC2 instance, EIP, security group, subnet, VPC, and internet gateway. World data stored on the instance will be lost.

---

## Resources & Sources

- [Terraform AWS Provider Documentation](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [Ansible Documentation — Getting Started](https://docs.ansible.com/ansible/latest/getting_started/)
- [Minecraft Server Download (Mojang)](https://www.minecraft.net/en-us/download/server)
- [Mojang Version Manifest API](https://launchermeta.mojang.com/mc/game/version_manifest.json)
- [Adoptium Temurin JDK](https://adoptium.net/installation/linux/)
- [systemd Service Configuration — ArchWiki](https://wiki.archlinux.org/title/systemd)
- [GitHub Actions — Encrypted Secrets](https://docs.github.com/en/actions/security-guides/encrypted-secrets)
- [hashicorp/setup-terraform GitHub Action](https://github.com/hashicorp/setup-terraform)
- [Basic writing and formatting syntax — GitHub Docs](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax)
