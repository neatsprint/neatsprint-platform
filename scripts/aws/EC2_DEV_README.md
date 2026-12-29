# NeatSprint EC2 Development Host Scripts

These scripts create and configure an Ubuntu 24.04 ARM64 EC2 development host for NeatSprint.
They use the `personal` AWS profile and `ap-south-1` region by default and keep SSH port 22
open only to your current public IP. They do not change S3, CloudFront, Route53, ACM or IAM.

Copies live in `D:\my\dev\ns`:

| File | Runs on | Purpose |
| :--- | :--- | :--- |
| `Create-NeatSprintEc2.ps1` | Laptop (Windows PowerShell 5.1 or 7) | Creates/reuses the EC2 instance, key pair, security group and SSH rule. |
| `Configure-NeatSprintEc2.ps1` | Laptop (Windows PowerShell 5.1 or 7) | Finds/starts the instance, refreshes the SSH rule, streams `setup-ec2-dev.sh` over SSH and runs it. |
| `setup-ec2-dev.sh` | EC2 instance (Ubuntu) | Installs dev tools, clones the repo, creates keys/.env and starts the stack. |
| `down.ps1` | Laptop (copy of `scripts/aws/down.ps1`, needs `pwsh` 7) | Terminates the instance and verifies the EBS volume is deleted. |

## Prerequisites

- AWS CLI installed and profile `personal` working (`aws sts get-caller-identity --profile personal`).
- OpenSSH client (`ssh`, `ssh-keygen`, `scp`) on the laptop.
- GitHub CLI (`gh`) signed in on the laptop (`gh auth status`; the configure script uses the
  existing token to sync auth and fetch private design docs by default).
- OpenCode CLI/Desktop signed in on the laptop (the configure script copies `auth.json`/
  `opencode.jsonc` by default so OpenCode works on EC2 without re-login).
- Existing `neatsprint-test` key pair and local private key
  `D:\my\dev\keys\neatsprint-test.pem` (the create script reuses or re-imports it; if the AWS
  key pair is missing it recreates the pair and saves the local key). Override the location with
  `-KeyPath` on `Create-NeatSprintEc2.ps1` / `Configure-NeatSprintEc2.ps1`, the
  `NEATSPRINT_KEY_DIR` environment variable, or `$HOME\.ssh` as fallback when
  `D:\my\dev\keys` does not exist.
- For the optional `down.ps1`: PowerShell 7 (`pwsh`), since it is the existing repo script.

## 1. Create the EC2 host (laptop, `personal` profile)

From `D:\my\dev\ns` in PowerShell:

```powershell
cd D:\my\dev\ns
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Create-NeatSprintEc2.ps1
```

Defaults:
- Name tag `neatsprint-test` (also used for the security group)
- Key pair `neatsprint-test` (`D:\my\dev\keys\neatsprint-test.pem`)
- **Spot first**: requests a one-time Spot instance (`SpotInstanceType=one-time`,
  `InstanceInterruptionBehavior=terminate`) with the same `t4g.small`, Ubuntu 24.04 LTS ARM64,
  30 GB gp3, IMDSv2 settings; if Spot capacity is unavailable or the instance does not reach
  `running` within `-SpotWaitSeconds` (default 60), it terminates any pending Spot instance and
  launches an On-Demand instance instead. The output prints the `Market` used (`spot` or
  `on-demand`).
- SSH ingress restricted to your current public IP (`/32`)

Options:

```powershell
.\Create-NeatSprintEc2.ps1 -InstanceType t4g.medium -Name neatsprint-dev
.\Create-NeatSprintEc2.ps1 -Profile personal -Region ap-south-1
.\Create-NeatSprintEc2.ps1 -SpotWaitSeconds 90
.\Create-NeatSprintEc2.ps1 -OnDemand        # skip Spot and launch On-Demand directly
.\Create-NeatSprintEc2.ps1 -KeyPath D:\my\dev\keys\custom.pem
```

Spot instances can be reclaimed by AWS at any time (one-time request, interruption terminates
the instance and its `DeleteOnTermination` volume). This dev host is reproducible with
`Configure-NeatSprintEc2.ps1`; use `-OnDemand` if you need an instance that will not be
interrupted. Existing stopped/running instances are reused regardless of market type.

If an active instance with the `Name` tag exists, the script starts it if stopped, updates the
SSH rule to your current IP and prints its connection details; otherwise it creates a new one.
It stops after the instance is running and prints the `Configure` command.

## 2. Configure the development environment (laptop → EC2)

```powershell
cd D:\my\dev\ns
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Configure-NeatSprintEc2.ps1
```

What it does:
1. Finds the active instance by tag `neatsprint-test` (or pass `-InstanceId i-...`), starts it if
   stopped, and refreshes port 22 ingress to your current public IP.
2. Waits for SSH, then streams `setup-ec2-dev.sh` (next to the script) to the instance and runs it.
3. By default syncs your existing laptop GitHub CLI token to EC2 over SSH stdin (never printed),
   configures `gh` and `git` identity on EC2, and initializes the private design-doc submodules
   (`neatsprint-docs`, `neatsprint-website`, `neatsprint-blogs`). This puts the conversation log,
   `DEVELOPMENT_PLAN.md`, `AGENT_OPERATIONS_PLAN.md`, ADRs and `SECURITY.md` into
   `~/neatsprint-platform/services/neatsprint-docs` so an OpenCode session there knows what is
   next.
4. By default copies your laptop OpenCode auth/config
   (`%USERPROFILE%\.local\share\opencode\auth.json` and
   `%USERPROFILE%\.config\opencode\opencode.jsonc`) to the EC2 `ubuntu` profile (files mode 600).

Options:

```powershell
.\Configure-NeatSprintEc2.ps1 -InstanceId i-0123456789abcdef0
.\Configure-NeatSprintEc2.ps1 -Ref main -NoStack     # install tools + clone repo/env, skip stack start
.\Configure-NeatSprintEc2.ps1 -KeyPath D:\my\dev\keys\neatsprint-test.pem
.\Configure-NeatSprintEc2.ps1 -SkipGitHubAuth        # do not send GitHub token; private docs skipped
.\Configure-NeatSprintEc2.ps1 -SkipOpenCodeAuth      # do not copy OpenCode auth; sign in on EC2 with /connect
```

The laptop script uses `personal` only to describe/start the instance and update its security
group; the instance work itself runs over SSH with the key pair.

> Security note: with default options the EC2 host stores your GitHub CLI token (in `ubuntu`'s
> `gh` config) and OpenCode provider auth so the agent there can work without re-login. Treat the
> instance as owner-equivalent: keep the SSH key private, restrict port 22 to your IP, and
> terminate the host (`down.ps1`) when not in use. Use `-SkipGitHubAuth` / `-SkipOpenCodeAuth`
> if you prefer to sign in manually on EC2.

## 3. The shell script inside EC2

`setup-ec2-dev.sh` can be run directly inside the instance as well. The configure script leaves a
copy at `/tmp/neatsprint-ec2-dev-setup.sh` (or copy it yourself):

```powershell
scp -i "D:\my\dev\keys\neatsprint-test.pem" .\setup-ec2-dev.sh ubuntu@<EC2_PUBLIC_IP>:/tmp/setup-ec2-dev.sh
ssh -i "D:\my\dev\keys\neatsprint-test.pem" ubuntu@<EC2_PUBLIC_IP> "bash /tmp/setup-ec2-dev.sh --ref main"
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
- Node.js 22 (NodeSource), `uv`, GitHub CLI (`gh`) and OpenCode CLI (`curl -fsSL https://opencode.ai/v2/install | bash`, symlinked to `/usr/local/bin/opencode`)
- Clones/refreshes the NeatSprint platform repo at `~/neatsprint-platform`, checks out the chosen
  `--ref`, initializes public submodules, and initializes the private design-doc submodules when
  `gh` is authenticated on the host
- Generates `infra/keys/jwt-*.pem` and `.env` with fresh random secrets if missing (preserves an
  existing `.env` and ignored files)
- Unless `--no-stack`, runs `COMPOSE_PARALLEL_LIMIT=1 ./scripts/bootstrap.sh` (build + health
  checks + demo seed). First build can take several minutes.

## 3.1 Start OpenCode on EC2 and ask "What is next"

After `Configure-NeatSprintEc2.ps1` completes (default options sync GitHub/OpenCode auth and
private docs):

```powershell
ssh -t -i "D:\my\dev\keys\neatsprint-test.pem" ubuntu@<EC2_PUBLIC_IP>
cd ~/neatsprint-platform
opencode
```

Ask `What is next?` in the OpenCode session. It reads `AGENTS.md` → the private
`services/neatsprint-docs/` files (`agent/conversation.md`, `DEVELOPMENT_PLAN.md`,
`AGENT_OPERATIONS_PLAN.md`, `DECISIONS.md`, `SECURITY.md`) and can continue the backlog there.
If private docs are missing, either rerun `Configure-NeatSprintEc2.ps1` (without
`-SkipGitHubAuth`) or on EC2 run `gh auth login`, `gh auth setup-git`, then:

```bash
cd ~/neatsprint-platform
git -c submodule.services/neatsprint-docs.update=checkout \
    -c submodule.services/neatsprint-website.update=checkout \
    -c submodule.services/neatsprint-blogs.update=checkout \
    submodule update --init services/neatsprint-docs services/neatsprint-website services/neatsprint-blogs
```

If OpenCode asks for login, run `opencode` and use `/connect` (or rerun Configure without
`-SkipOpenCodeAuth`). The project agent prompts in `.opencode/agents` are in the repo; the
repo-level permission config (AIO-02) is still pending owner input, so OpenCode on EC2 uses the
current default permissions until that is added.

## 4. Access the running stack from the laptop

Create SSH tunnels to the instance (no inbound ports other than 22 are opened):

```powershell
ssh -i "D:\my\dev\keys\neatsprint-test.pem" -N `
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
pwsh -NoProfile -ExecutionPolicy Bypass -File D:\my\dev\ns\down.ps1
```

Optional cleanup of the free resources: `pwsh ... -Force -DeleteSecurityGroup -DeleteKeyPair`
(the local `.pem` is kept; the next create re-imports it).

## Notes

- The instance is disposable: rerunning `Configure-NeatSprintEc2.ps1` resets the repo checkout and
  refreshes tooling while preserving `.env`, `infra/keys` and Docker volumes.
- EC2 does not receive your laptop `.env`/keys; it creates its own dev `.env` and JWT keys. With
  default options it receives your existing GitHub CLI token and OpenCode auth (see the security
  note above) so it can read private docs and start OpenCode without re-login.
- The create/configure scripts are self-contained in `D:\my\dev\ns` and do not require the local
  platform checkout to exist; however the laptop needs `gh auth` and OpenCode auth present if you
  want the default auth/docs sync.
- Plan and document state for an EC2 agent asking "What is next": `AGENTS.md` (repo root),
  `services/neatsprint-docs/agent/conversation.md`, `services/neatsprint-docs/DEVELOPMENT_PLAN.md`
  §8.3 (`IMP-AIO-01..12`), and `services/neatsprint-docs/AGENT_OPERATIONS_PLAN.md` §5/§6.
