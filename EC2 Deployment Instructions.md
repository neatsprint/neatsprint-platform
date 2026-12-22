## 1. Cheapest practical EC2 instance

For a temporary test host with light traffic:

| Instance | Spec | Recommendation |
|---|---|---|
| **`t4g.small`** | 2 vCPU, 2 GiB RAM, ARM64 | **Cheapest practical choice.** Add 2 GB swap and build sequentially. Tight but usable for the full Compose stack. |
| **`t4g.medium`** | 2 vCPU, 4 GiB RAM, ARM64 | **Safest cheap choice** if the build runs out of memory or containers get OOM-killed on `t4g.small`. |
| `t3.micro` / `t2.micro` | ~1 GiB RAM | **Not recommended** — too small for Postgres + Redis + MinIO + 10 services + web. |
| `t3.small` | 2 vCPU, 2 GiB RAM, x86 | Fallback if there is any ARM64 wheel problem. |

Use **30 GB gp3** storage (Docker images and build cache need room). Approximate cost for `t4g.small` is roughly **$0.015–0.020/hour** plus ~$2.40/month for 30 GB gp3, depending on region; check the EC2 pricing page for your region. Stop the instance when not testing to avoid compute charges.

We will use SSH port forwarding, so only port **22** needs to be open. This avoids exposing the web/API ports publicly and keeps the current `localhost` CSP/CORS/session assumptions working for testing.

---

## 1.1 Automated provisioning and teardown (recommended)

Instead of running the manual steps in sections 2-4, use the pair of scripts in `scripts/aws/`. They default to the `personal` profile and `ap-south-1` region.

**Windows (PowerShell 7):**

```powershell
./scripts/aws/up.ps1          # create/start host + install everything on EC2
./scripts/aws/down.ps1        # terminate host, verify EBS volumes deleted (asks to confirm)
./scripts/aws/down.ps1 -Force # non-interactive teardown
```

**Linux / macOS / WSL / Git Bash:**

```bash
./scripts/aws/up.sh
./scripts/aws/down.sh
./scripts/aws/down.sh --yes
```

What `up` does automatically:

1. If an instance tagged `Name=neatsprint-test` already exists (running or stopped), it reuses it, starts it if needed, refreshes the security-group SSH rule for your current public IP, then re-runs the setup.
2. Otherwise it creates the default VPC/subnet if missing, latest Ubuntu 24.04 ARM64 AMI, key pair, SSH-only security group and a `t4g.small` with a 30 GB gp3 volume (IMDSv2 required).
3. It streams `scripts/aws/remote-setup.sh` over SSH: installs packages, adds 2 GB swap, installs Docker + Compose, clones/checks out the repo (`main` by default), generates JWT keys, creates `.env` with fresh random secrets, and runs `COMPOSE_PARALLEL_LIMIT=1 ./scripts/bootstrap.sh` (build, wait for health, seed `acme-labs`).
4. It prints the SSH, tunnel and URL summary at the end.

Common options (PowerShell `-Profile`, `-InstanceType`, `-Ref`, `-SkipSetup`; bash `--profile`, `--instance-type`, `--ref`, `--skip-setup`; both also accept name/key/volume overrides):

```powershell
./scripts/aws/up.ps1 -InstanceType t4g.medium -Ref main
./scripts/aws/up.ps1 -SkipSetup    # only create/start the host
./scripts/aws/down.ps1 -Force -DeleteSecurityGroup -DeleteKeyPair
```

- **Stop vs terminate:** stopping keeps the disk, data and Docker cache (cheapest quick pause). `down` terminates the instance; its attached EBS volume is deleted, so the next `up` starts from a fresh seed. The key pair and security group are kept (free) for reuse. The local `.pem` is never deleted; if the AWS key pair is deleted, `up` re-imports the local public key automatically.
- **Data you want to keep across a termination:** dump Postgres/MinIO to S3 before running `down`; everything else is reproducible from the repo.
- **Key pair:** `neatsprint-test` is reused. If the AWS key pair exists but the local `~/.ssh/neatsprint-test.pem` is missing or corrupt, `up` stops with an error; restore the key or pass a new `--key-name` / `-KeyName`.
- The scripts require `aws` CLI, `ssh`, `ssh-keygen`, `base64`; `up.sh` also needs `curl`. The `up` scripts need the corresponding local private key only for the SSH setup phase.

---

## 2. Create the EC2 host with the `personal` profile

Run these in **PowerShell** on your Windows machine.

### Confirm the profile exists

Create it first if needed:

```powershell
# Either access keys:
aws configure --profile personal

# Or SSO / IAM Identity Center:
aws configure sso --profile personal
aws sso login --profile personal
```

Then verify — every command below explicitly uses `--profile personal`, so your existing default/`laksirif` profile is untouched:

```powershell
$Profile = "personal"
$Region  = "ap-south-1"   # Mumbai; choose a region near you

aws sts get-caller-identity --profile $Profile
```

### Create networking, key pair and security group

```powershell
# Default VPC (create one if the new account has none)
$VpcId = aws ec2 describe-vpcs --profile $Profile --region $Region `
  --filters "Name=isDefault,Values=true" `
  --query "Vpcs[0].VpcId" --output text

if ([string]::IsNullOrWhiteSpace($VpcId) -or $VpcId -eq "None") {
  aws ec2 create-default-vpc --profile $Profile --region $Region | Out-Null
  $VpcId = aws ec2 describe-vpcs --profile $Profile --region $Region `
    --filters "Name=isDefault,Values=true" `
    --query "Vpcs[0].VpcId" --output text
}

$SubnetId = aws ec2 describe-subnets --profile $Profile --region $Region `
  --filters "Name=vpc-id,Values=$VpcId" "Name=default-for-az,Values=true" `
  --query "Subnets[0].SubnetId" --output text

# Latest Ubuntu 24.04 LTS ARM64 AMI
$AmiId = aws ec2 describe-images --profile $Profile --region $Region `
  --owners 099720109477 `
  --filters "Name=name,Values=ubuntu/images/hvm-ssd*/ubuntu-noble-24.04-arm64-server-*" "Name=state,Values=available" `
  --query "sort_by(Images,&CreationDate)[-1].ImageId" --output text

Write-Host "VPC=$VpcId Subnet=$SubnetId AMI=$AmiId"

# Output: VPC=vpc-0c3ccf96b2155496c Subnet=subnet-0139f0986a1a1d3f2 AMI=ami-0209a4f7d15e83b70

# SSH key pair
$KeyName = "neatsprint-test"
$KeyPath = Join-Path $env:USERPROFILE ".ssh\neatsprint-test.pem"
New-Item -ItemType Directory -Force (Split-Path $KeyPath) | Out-Null
# Request JSON so the PEM is decoded as a single string with its real newlines intact.
# Do not pipe KeyMaterial through Set-Content -NoNewline: that joins every line onto one
# line and OpenSSH rejects the key with "invalid format".
$KeyPem = aws ec2 create-key-pair --profile $Profile --region $Region `
  --key-name $KeyName --query KeyMaterial --output json | ConvertFrom-Json
[System.IO.File]::WriteAllText($KeyPath, $KeyPem, [System.Text.Encoding]::ASCII)
icacls $KeyPath /inheritance:r /grant:r "${env:USERNAME}:(F)"

# Fail fast if the saved key cannot be parsed
ssh-keygen -y -f $KeyPath | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Private key $KeyPath failed to parse; do not continue" }

# Security group: SSH from your current IP only
$MyIp = (Invoke-RestMethod -Uri "https://checkip.amazonaws.com").Trim()
$SgId = aws ec2 create-security-group --profile $Profile --region $Region `
  --group-name neatsprint-test `
  --description "NeatSprint test host (SSH only)" `
  --vpc-id $VpcId --query GroupId --output text

aws ec2 authorize-security-group-ingress --profile $Profile --region $Region `
  --group-id $SgId --protocol tcp --port 22 --cidr "$MyIp/32"

Write-Host "SG=$SgId AllowedIP=$MyIp"

# Output: `SG=sg-0fc77611f5493bbf3 AllowedIP=112.134.194.192`
```

If `create-key-pair` or `create-security-group` says the name already exists, choose a different name or reuse the existing one. AWS only returns the private key once, at creation time; if the local `.pem` is missing or corrupted, create a new key pair with a new name (e.g. `neatsprint-test-2`) and re-run the key block with that name. If the `.pem` is just missing line breaks from the earlier `Set-Content -NoNewline` version of this guide, you can repair the existing file in place instead of creating a new key pair:

```powershell
$KeyPath = Join-Path $env:USERPROFILE ".ssh\neatsprint-test.pem"
$t = [System.IO.File]::ReadAllText($KeyPath)
if ($t -notmatch '(?s)-----BEGIN (RSA )?PRIVATE KEY-----\s*(.+?)\s*-----END (RSA )?PRIVATE KEY-----') { throw "Not a PEM private key" }
$header = if ($Matches[1]) { "RSA PRIVATE KEY" } else { "PRIVATE KEY" }
$body = ($Matches[2] -replace '\s', '')
$sb = [System.Text.StringBuilder]::new()
[void]$sb.Append("-----BEGIN $header-----`n")
for ($i = 0; $i -lt $body.Length; $i += 64) { [void]$sb.Append($body.Substring($i, [Math]::Min(64, $body.Length - $i))); [void]$sb.Append("`n") }
[void]$sb.Append("-----END $header-----`n")
icacls $KeyPath /inheritance:r /grant:r "${env:USERNAME}:(F)"
[System.IO.File]::WriteAllText($KeyPath, $sb.ToString(), [System.Text.Encoding]::ASCII)
ssh-keygen -y -f $KeyPath | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Private key $KeyPath failed to parse" }
```

### Launch the instance

```powershell
$InstanceId = aws ec2 run-instances --profile $Profile --region $Region `
  --image-id $AmiId `
  --instance-type t4g.small `
  --key-name $KeyName `
  --security-group-ids $SgId `
  --subnet-id $SubnetId `
  --associate-public-ip-address `
  --block-device-mappings '[{"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":30,"VolumeType":"gp3","DeleteOnTermination":true}}]' `
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=neatsprint-test}]' `
  --query "Instances[0].InstanceId" --output text

aws ec2 wait instance-running --profile $Profile --region $Region --instance-ids $InstanceId

$PublicIp = aws ec2 describe-instances --profile $Profile --region $Region `
  --instance-ids $InstanceId `
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text

Write-Host "Instance=$InstanceId PublicIP=$PublicIp"

# Output: `Instance=i-073e6d27aa29c83cc PublicIP=43.204.112.173`
```

If you want to use `t4g.medium` instead, change `--instance-type`. You can also resize later:

```powershell
aws ec2 stop-instances --profile $Profile --region $Region --instance-ids $InstanceId
aws ec2 wait instance-stopped --profile $Profile --region $Region --instance-ids $InstanceId
aws ec2 modify-instance-attribute --profile $Profile --region $Region `
  --instance-id $InstanceId --instance-type '{"Value":"t4g.medium"}'
aws ec2 start-instances --profile $Profile --region $Region --instance-ids $InstanceId
```

---

## 3. Deploy NeatSprint on the EC2 instance

SSH into the instance from PowerShell:

```powershell
ssh -i $KeyPath ubuntu@$PublicIp
```

Then run the following on the **Ubuntu instance**:

### 3.1 Install Docker, Git, Python and add swap

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl git openssl python3

# Recommended on t4g.small (2 GiB RAM)
if [ ! -f /swapfile ]; then
  sudo fallocate -l 2G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
fi

# Docker Engine + Compose plugin
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

sudo usermod -aG docker ubuntu
newgrp docker

docker --version
docker compose version
```

### 3.2 Clone the repository and generate JWT keys

```bash
cd ~
git clone --recurse-submodules https://github.com/neatsprint/neatsprint-platform.git
cd neatsprint-platform

# Optional: pin the hardening commit we prepared
git checkout main
git submodule update --init --recursive
git log -1 --oneline

mkdir -p infra/keys
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out infra/keys/jwt-private.pem
openssl rsa -pubout -in infra/keys/jwt-private.pem -out infra/keys/jwt-public.pem
chmod 644 infra/keys/jwt-private.pem infra/keys/jwt-public.pem
mkdir -p backups && chmod 777 backups
```

### 3.3 Create `.env`

Keep `NEXT_PUBLIC_API_BASE_URL=http://localhost:8000/api/v1` and `API_INTERNAL_URL=http://gateway/api/v1` — we will reach them through the SSH tunnel, so the existing localhost origins/CSP/CORS work unchanged.

```bash
cp .env.example .env

# Replace local defaults with fresh test secrets
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -hex 16)|" .env
sed -i "s|^MINIO_ROOT_PASSWORD=.*|MINIO_ROOT_PASSWORD=$(openssl rand -hex 16)|" .env
sed -i "s|^BOOTSTRAP_TOKEN=.*|BOOTSTRAP_TOKEN=$(openssl rand -hex 24)|" .env
sed -i "s|^MFA_ENCRYPTION_KEY=.*|MFA_ENCRYPTION_KEY=$(openssl rand -base64 32)|" .env
sed -i "s|^INTEGRATION_ENCRYPTION_KEY=.*|INTEGRATION_ENCRYPTION_KEY=$(openssl rand -hex 16)|" .env
sed -i "s|^NEXT_PUBLIC_DEMO_CREDENTIALS=.*|NEXT_PUBLIC_DEMO_CREDENTIALS=0|" .env
```

Optional: set `GOOGLE_CLIENT_ID=` empty (default) — Google sign-in is not needed for the basic test.

### 3.4 Build and start the stack

Mark the helper scripts executable (they are checked out without the exec bit), then run the bootstrap. On `t4g.small`, build sequentially to reduce peak memory usage:

```bash
chmod +x scripts/bootstrap.sh scripts/staging.sh scripts/security/verify_audit_immutability.sh
COMPOSE_PARALLEL_LIMIT=1 ./scripts/bootstrap.sh
```

This builds all services, starts the Compose stack, waits for health checks and seeds the `acme-labs` demo tenant. First build will take several minutes. If it fails partway from memory pressure, rerun it — completed Docker layers are reused — or resize to `t4g.medium` as shown above.

Verify on the instance:

```bash
docker compose ps
curl -fsS http://localhost:8000/ping
curl -fsS -o /dev/null -w "%{http_code}\n" http://localhost:3000/login
```

Expect `pong` and `200`.

---

## 4. Open the app from your Windows machine via SSH tunnel

Run this in a **new PowerShell window on your PC** (keep it open while testing). A fresh window does not have the earlier `$KeyPath`/`$PublicIp` variables, so set them first (`$PublicIp` is the value printed by `describe-instances` above, or re-fetch it with `aws ec2 describe-instances --profile personal --region ap-south-1 --instance-ids $InstanceId --query "Reservations[0].Instances[0].PublicIpAddress" --output text`):

```powershell
$KeyPath  = Join-Path $env:USERPROFILE ".ssh\neatsprint-test.pem"
$PublicIp = "<your-instance-public-ip>"   # from the launch step above

ssh -i $KeyPath -N `
  -L 3000:127.0.0.1:3000 `
  -L 8000:127.0.0.1:8000 `
  -L 8025:127.0.0.1:8025 `
  -L 8089:127.0.0.1:8089 `
  -L 9001:127.0.0.1:9001 `
  ubuntu@$PublicIp
```

> If your local NeatSprint stack is running, stop it first (`docker compose down`) so local ports `3000` and `8000` are free.

Then open in your browser:

| Surface | URL |
|---|---|
| Web app | `http://localhost:3000` |
| API gateway | `http://localhost:8000/api/v1` |
| Mailpit (emails) | `http://localhost:8025` |
| Traefik dashboard | `http://localhost:8089` |
| MinIO console | `http://localhost:9001` |

Demo login:

- `owner@acme-labs.com`
- `NeatSprint!2026`

(Even with `NEXT_PUBLIC_DEMO_CREDENTIALS=0`, the seeded accounts still exist; the flag only hides the credentials preview on the login page. Change the password for `/me/security` if you want.)

### Optional: test the desktop agent against EC2

With the SSH tunnel still open, launch the desktop agent on your PC. It defaults to `localhost:8000` and `localhost:3000`, which now point to EC2 through the tunnel. If you need to set them explicitly:

```powershell
$env:NEATSPRINT_API_BASE = "http://localhost:8000/api/v1"
$env:NEATSPRINT_WEB_BASE = "http://localhost:3000"
# then launch the desktop app from the same PowerShell window
```

---

## 5. Cost control / cleanup

Stop the instance when you are not testing (compute charges stop; EBS storage still costs a small amount):

```powershell
aws ec2 stop-instances --profile personal --region $Region --instance-ids $InstanceId
```

Verify it is stopped
```powershell
aws ec2 describe-instances --profile personal --region ap-south-1 `
  --filters "Name=tag:Name,Values=neatsprint-test" `
  --query "Reservations[].Instances[].{InstanceId:InstanceId,State:State.Name,Type:InstanceType,PublicIp:PublicIpAddress,Launched:LaunchTime}" `
  --output table
  
# Wait until the stop has fully completed (in case you check right after issuing it)
aws ec2 wait instance-stopped --profile personal --region ap-south-1 --instance-ids i-073e6d27aa29c83cc

# Confirm the instance is stopped with a direct ID lookup
aws ec2 describe-instances --profile personal --region ap-south-1 `
  --instance-ids i-073e6d27aa29c83cc `
  --query "Reservations[0].Instances[0].State.Name" --output text
```

Start it later — the public IP may change, so re-fetch it:

```powershell
aws ec2 start-instances --profile personal --region $Region --instance-ids $InstanceId
aws ec2 wait instance-running --profile personal --region $Region --instance-ids $InstanceId
$PublicIp = aws ec2 describe-instances --profile personal --region $Region `
  --instance-ids $InstanceId `
  --query "Reservations[0].Instances[0].PublicIpAddress" --output text
Write-Host $PublicIp
```

When finished, terminate everything:

```powershell
aws ec2 terminate-instances --profile personal --region $Region --instance-ids $InstanceId
# after the instance is fully terminated:
aws ec2 delete-key-pair --profile personal --region $Region --key-name $KeyName
aws ec2 delete-security-group --profile personal --region $Region --group-id $SgId
```

The 30 GB EBS volume is deleted automatically on termination because `DeleteOnTermination` is true.

---

## Notes before you run it

- Do **not** open ports `3000`/`8000` publicly yet. The web app still has `localhost`-based CSP/CORS/public-URL defaults; the SSH tunnel is the safe way to test it.
- Only SSH is exposed in the security group, restricted to your current IP. If your home IP changes, add your new IP to the security group.
- The stack runs on ARM64 with `t4g.*`. The current images (`minio`, `pgvector`, `mailpit`, Traefik, Python/Node bases) support ARM64; if any Python wheel fails to build, use `t3.small`/`t3.medium` as an x86 fallback.
- Do not start ClamAV or the observability profile on `t4g.small`; they add significant memory. `COMPOSE_PARALLEL_LIMIT=1` plus 2 GB swap is recommended for the first build.
- Record the cloned commit (`git log -1 --oneline`) so we know exactly what was tested.

Once this EC2 deployment is up and you confirm the web/API are reachable through the tunnel, we can move to the **S3 website**, then the **S3 blog and first post**.