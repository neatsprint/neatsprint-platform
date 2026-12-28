# NeatSprint EC2 Development Host Scripts

These scripts create and configure an Ubuntu 24.04 ARM64 EC2 development host for NeatSprint.
They use the `personal` AWS profile and `ap-south-1` region by default and keep SSH port 22
open only to your current public IP. They do not change S3, CloudFront, Route53, ACM or IAM.

Copies live in `C:\my\dev\ns`:

| File | Runs on | Purpose |
| :--- | :--- | :--- |
| `Create-NeatSprintEc2.ps1` | Laptop (Windows PowerShell 5.1 or 7) | Creates/reuses the EC2 instance, key pair, security group and SSH rule. |
| `Configure-NeatSprintEc2.ps1` | Laptop (Windows PowerShell 5.1 or 7) | Finds/starts the instance, refreshes the SSH rule, streams `setup-ec2-dev.sh` over SSH and runs it. |
| `setup-ec2-dev.sh` | EC2 instance (Ubuntu) | Installs dev tools, clones the repo, creates keys/.env and starts the stack. |
| `down.ps1` | Laptop (copy of `scripts/aws/down.ps1`, needs `pwsh` 7) | Terminates the instance and verifies the EBS volume is deleted. |

## Prerequisites

- AWS CLI installed and profile `personal` working (`aws sts get-caller-identity --profile personal`).
- OpenSSH client (`ssh`, `ssh-keygen`, `scp`) on the laptop.
- Existing `neatsprint-test` key pair and local private key
  `%USERPROFILE%\.ssh\neatsprint-test.pem` (the create script reuses or re-imports it; if the AWS
  key pair is missing it recreates the pair and saves the local key).
- For the optional `down.ps1`: PowerShell 7 (`pwsh`), since it is the existing repo script.

## 1. Create the EC2 host (laptop, `personal` profile)

From `C:\my\dev\ns` in PowerShell:

```powershell
cd C:\my\dev\ns
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Create-NeatSprintEc2.ps1
```

Defaults:
- Name tag `neatsprint-test` (also used for the security group)
- Key pair `neatsprint-test` (`%USERPROFILE%\.ssh\neatsprint-test.pem`)
- `t4g.small`, Ubuntu 24.04 LTS ARM64, 30 GB gp3, IMDSv2 required
- SSH ingress restricted to your current public IP (`/32`)

Options:

```powershell
.\Create-NeatSprintEc2.ps1 -InstanceType t4g.medium -Name neatsprint-dev
.\Create-NeatSprintEc2.ps1 -Profile personal -Region ap-south-1
```

If an active instance with the `Name` tag exists, the script starts it if stopped, updates the
SSH rule to your current IP and prints its connection details; otherwise it creates a new one.
It stops after the instance is running and prints the `Configure` command.

## 2. Configure the development environment (laptop → EC2)

```powershell
cd C:\my\dev\ns
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Configure-NeatSprintEc2.ps1
```

What it does:
1. Finds the active instance by tag `neatsprint-test` (or pass `-InstanceId i-...`), starts it if
   stopped, and refreshes port 22 ingress to your current public IP.
2. Waits for SSH, then streams `setup-ec2-dev.sh` (next to the script) to the instance and runs it.

Options:

```powershell
.\Configure-NeatSprintEc2.ps1 -InstanceId i-0123456789abcdef0
.\Configure-NeatSprintEc2.ps1 -Ref main -NoStack     # install tools + clone repo/env, skip stack start
.\Configure-NeatSprintEc2.ps1 -KeyPath C:\Users\me\.ssh\neatsprint-test.pem
```

The laptop script uses `personal` only to describe/start the instance and update its security
group; the instance work itself runs over SSH with the key pair.

## 3. The shell script inside EC2

`setup-ec2-dev.sh` can be run directly inside the instance as well. The configure script leaves a
copy at `/tmp/neatsprint-ec2-dev-setup.sh` (or copy it yourself):

```powershell
scp -i "$HOME\.ssh\neatsprint-test.pem" .\setup-ec2-dev.sh ubuntu@<EC2_PUBLIC_IP>:/tmp/setup-ec2-dev.sh
ssh -i "$HOME\.ssh\neatsprint-test.pem" ubuntu@<EC2_PUBLIC_IP> "bash /tmp/setup-ec2-dev.sh --ref main"
```

Options inside EC2:

```bash
bash /tmp/setup-ec2-dev-setup.sh --ref main
bash /tmp/setup-ec2-dev-setup.sh --ref main --no-stack
bash /tmp/setup-ec2-dev-setup.sh --repo-url https://github.com/neatsprint/neatsprint-platform.git --dir ~/neatsprint-platform
```

What it installs/configures:
- apt base packages (`git`, `curl`, `openssl`, Python 3 + venv/pip, build tools, `jq`, `unzip`)
- 2 GB swap (for small instances)
- Docker Engine + Compose plugin, adds the login user to the `docker` group
- Node.js 22 (NodeSource) and `uv`
- Clones/refreshes the NeatSprint platform repo at `~/neatsprint-platform`, checks out the chosen
  `--ref`, initializes public submodules (private `neatsprint-docs`/`-website`/`-blogs` stay
  optional and require GitHub auth on the EC2 host)
- Generates `infra/keys/jwt-*.pem` and `.env` with fresh random secrets if missing (preserves an
  existing `.env` and ignored files)
- Unless `--no-stack`, runs `COMPOSE_PARALLEL_LIMIT=1 ./scripts/bootstrap.sh` (build + health
  checks + demo seed). First build can take several minutes.

## 4. Access the running stack from the laptop

Create SSH tunnels to the instance (no inbound ports other than 22 are opened):

```powershell
ssh -i "$HOME\.ssh\neatsprint-test.pem" -N `
  -L 3000:127.0.0.1:3000 -L 8000:127.0.0.1:8000 -L 8025:127.0.0.1:8025 `
  -L 8089:127.0.0.1:8089 -L 9001:127.0.0.1:9001 ubuntu@<EC2_PUBLIC_IP>
```

Then on the laptop:
- Web: `http://localhost:3000`
- API gateway: `http://localhost:8000/api/v1`
- Mailpit: `http://localhost:8025`
- Traefik: `http://localhost:8089`
- MinIO console: `http://localhost:9001`

## 5. Stop or terminate

- Stop (keeps disk/Docker cache): EC2 console or `aws ec2 stop-instances --instance-ids <id> --profile personal --region ap-south-1`.
- Terminate and verify the EBS volume is gone (existing helper, needs `pwsh`):

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File C:\my\dev\ns\down.ps1
```

Optional cleanup of the free resources: `pwsh ... -Force -DeleteSecurityGroup -DeleteKeyPair`
(the local `.pem` is kept; the next create re-imports it).

## Notes

- The instance is disposable: rerunning `Configure-NeatSprintEc2.ps1` resets the repo checkout and
  refreshes tooling while preserving `.env`, `infra/keys` and Docker volumes.
- EC2 does not receive your laptop `.env`/keys or GitHub/OpenCode/AWS profiles; it creates its own
  dev `.env` and JWT keys. To pull private design docs, authenticate GitHub on the EC2 host or
  clone them separately; the public platform repo and stack work without them.
- The create/configure scripts are self-contained in `C:\my\dev\ns` and do not require the local
  platform checkout to exist.
