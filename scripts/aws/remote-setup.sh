#!/usr/bin/env bash
# Provision (or refresh) the NeatSprint test stack on an Ubuntu ARM64 EC2 host.
# Streamed over SSH by up.ps1 / up.sh. Safe to re-run after a stop/start.
set -euo pipefail

REF="${NEATSPRINT_REF:-main}"
while [ $# -gt 0 ]; do
  case "$1" in
    --ref)
      [ $# -ge 2 ] || { echo "--ref needs a value" >&2; exit 2; }
      REF="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

REPO_URL="${NEATSPRINT_REPO_URL:-https://github.com/neatsprint/neatsprint-platform.git}"
REPO_DIR="${NEATSPRINT_DIR:-$HOME/neatsprint-platform}"
TARGET_USER="$(id -un)"

step() { printf '\n\033[36m==> %s\033[0m\n' "$1"; }

step "Installing base packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get update -y
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl git openssl python3

if [ ! -f /swapfile ]; then
  step "Adding 2 GB swap"
  sudo fallocate -l 2G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile >/dev/null
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  step "Installing Docker Engine + Compose plugin"
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo DEBIAN_FRONTEND=noninteractive apt-get update -y
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
sudo systemctl enable --now docker >/dev/null 2>&1 || true
sudo usermod -aG docker "$TARGET_USER"

step "Checking out $REF into $REPO_DIR"
if [ -d "$REPO_DIR/.git" ]; then
  # The EC2 test host is disposable: discard local edits/mode changes (e.g. a manual chmod)
  # so checkout never fails. Ignored files (.env, infra/keys, backups) are preserved.
  git -C "$REPO_DIR" reset --hard
  git -C "$REPO_DIR" clean -fd
  git -C "$REPO_DIR" fetch --prune origin
else
  git clone "$REPO_URL" "$REPO_DIR"
  git -C "$REPO_DIR" fetch --prune origin
fi
if git -C "$REPO_DIR" show-ref --verify --quiet "refs/remotes/origin/$REF"; then
  git -C "$REPO_DIR" checkout -f -B "$REF" "origin/$REF"
elif git -C "$REPO_DIR" show-ref --verify --quiet "refs/tags/$REF"; then
  git -C "$REPO_DIR" checkout -f --detach "$REF"
else
  # Allow a commit SHA (or any ref already present in the clone).
  git -C "$REPO_DIR" checkout -f --detach "$REF"
fi
git -C "$REPO_DIR" submodule update --init --recursive --force
git -C "$REPO_DIR" log -1 --oneline

cd "$REPO_DIR"
chmod +x scripts/bootstrap.sh scripts/staging.sh scripts/security/verify_audit_immutability.sh 2>/dev/null || true

step "Preparing JWT keys and data directories"
mkdir -p infra/keys
if [ ! -f infra/keys/jwt-private.pem ]; then
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out infra/keys/jwt-private.pem
fi
openssl rsa -pubout -in infra/keys/jwt-private.pem -out infra/keys/jwt-public.pem 2>/dev/null
chmod 644 infra/keys/jwt-private.pem infra/keys/jwt-public.pem
mkdir -p backups
chmod 777 backups

if [ ! -f .env ]; then
  step "Creating .env with fresh secrets"
  cp .env.example .env
  set_env() {
    local key="$1" value="$2"
    if grep -q "^${key}=" .env; then
      sed -i "s|^${key}=.*|${key}=${value}|" .env
    else
      printf '%s=%s\n' "$key" "$value" >> .env
    fi
  }
  set_env POSTGRES_PASSWORD "$(openssl rand -hex 16)"
  set_env MINIO_ROOT_PASSWORD "$(openssl rand -hex 16)"
  set_env BOOTSTRAP_TOKEN "$(openssl rand -hex 24)"
  set_env MFA_ENCRYPTION_KEY "$(openssl rand -base64 32)"
  set_env INTEGRATION_ENCRYPTION_KEY "$(openssl rand -hex 16)"
  set_env NEXT_PUBLIC_DEMO_CREDENTIALS 0
else
  step "Keeping existing .env"
fi

step "Starting the stack (first build can take several minutes)"
if command -v sg >/dev/null 2>&1 && sg docker -c true >/dev/null 2>&1; then
  sg docker -c "cd '$REPO_DIR' && COMPOSE_PARALLEL_LIMIT=1 ./scripts/bootstrap.sh"
else
  sudo -u "$TARGET_USER" -g docker env HOME="$HOME" COMPOSE_PARALLEL_LIMIT=1 \
    bash -c "cd '$REPO_DIR' && ./scripts/bootstrap.sh"
fi

step "Stack ready"
curl -fsS http://localhost:8000/ping >/dev/null
printf 'Gateway ping OK on %s\n' "$(hostname)"
