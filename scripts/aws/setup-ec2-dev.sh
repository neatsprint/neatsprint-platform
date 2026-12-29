#!/usr/bin/env bash
# Configure a NeatSprint development environment inside an Ubuntu 24.04 EC2 instance.
# Run directly inside EC2 or streamed by Configure-NeatSprintEc2.ps1 over SSH.
#
# Usage:
#   bash setup-ec2-dev.sh [--ref main] [--no-stack] [--repo-url URL] [--dir PATH]
#
# Environment overrides: NEATSPRINT_REF, NEATSPRINT_REPO_URL, NEATSPRINT_DIR
set -euo pipefail

REF="${NEATSPRINT_REF:-main}"
REPO_URL="${NEATSPRINT_REPO_URL:-https://github.com/neatsprint/neatsprint-platform.git}"
REPO_DIR="${NEATSPRINT_DIR:-$HOME/neatsprint-platform}"
NO_STACK=0

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --ref)
      [ $# -ge 2 ] || { echo "--ref needs a value" >&2; exit 2; }
      REF="$2"; shift 2 ;;
    --no-stack)
      NO_STACK=1; shift ;;
    --repo-url)
      [ $# -ge 2 ] || { echo "--repo-url needs a value" >&2; exit 2; }
      REPO_URL="$2"; shift 2 ;;
    --dir)
      [ $# -ge 2 ] || { echo "--dir needs a value" >&2; exit 2; }
      REPO_DIR="$2"; shift 2 ;;
    --help|-h)
      usage; exit 0 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2 ;;
  esac
done

TARGET_USER="$(id -un)"
export PATH="$HOME/.opencode/bin:$HOME/.local/bin:$PATH"
step() { printf '\n\033[36m==> %s\033[0m\n' "$1"; }

step "Installing base packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get update -y
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
  ca-certificates curl git openssl python3 python3-venv python3-pip \
  build-essential jq unzip gnupg

if [ ! -f /swapfile ]; then
  step "Adding 2 GB swap"
  sudo fallocate -l 2G /swapfile || sudo dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile >/dev/null
  sudo swapon /swapfile
  echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
fi

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  step "Installing Docker Engine and Compose plugin"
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

if ! command -v node >/dev/null 2>&1 || [ "$(node -v | cut -d. -f1)" != "v22" ]; then
  step "Installing Node.js 22"
  curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y nodejs
fi

if ! command -v uv >/dev/null 2>&1; then
  step "Installing uv"
  curl -LsSf https://astral.sh/uv/install.sh | sudo env UV_INSTALL_DIR=/usr/local/bin sh
fi

if ! command -v gh >/dev/null 2>&1; then
  step "Installing GitHub CLI"
  sudo mkdir -p /etc/apt/keyrings
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    | sudo dd of=/etc/apt/keyrings/githubcli-archive-keyring.gpg status=none
  sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  sudo DEBIAN_FRONTEND=noninteractive apt-get update -y
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y gh
fi

if ! command -v opencode >/dev/null 2>&1; then
  step "Installing OpenCode CLI"
  curl -fsSL https://opencode.ai/v2/install | bash
  export PATH="$HOME/.opencode/bin:$HOME/.local/bin:$PATH"
  if command -v opencode >/dev/null 2>&1; then
    sudo ln -sf "$(command -v opencode)" /usr/local/bin/opencode
  else
    echo "WARNING: OpenCode binary not found after install; check $HOME/.opencode/bin" >&2
  fi
fi

step "Preparing the NeatSprint repository"
if [ -d "$REPO_DIR/.git" ]; then
  # The EC2 host is disposable: discard edits/mode changes; ignored files (.env, infra/keys) survive.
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
  git -C "$REPO_DIR" checkout -f --detach "$REF"
fi
git -C "$REPO_DIR" submodule update --init --recursive --force
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  step "Initializing private design-document submodules"
  git -C "$REPO_DIR" -c submodule.services/neatsprint-docs.update=checkout \
    -c submodule.services/neatsprint-website.update=checkout \
    -c submodule.services/neatsprint-blogs.update=checkout \
    submodule update --init services/neatsprint-docs services/neatsprint-website services/neatsprint-blogs \
    || echo "WARNING: private submodule update failed; private docs unavailable on EC2." >&2
else
  echo "GitHub CLI is not authenticated on this host; private docs submodules are skipped."
  echo "After Configure-NeatSprintEc2.ps1 syncs auth (or manual gh auth login), rerun this script."
fi
git -C "$REPO_DIR" log -1 --oneline

cd "$REPO_DIR"
chmod +x scripts/bootstrap.sh scripts/staging.sh scripts/security/verify_audit_immutability.sh 2>/dev/null || true

step "Preparing JWT keys, data directories and .env"
mkdir -p infra/keys backups
if [ ! -f infra/keys/jwt-private.pem ]; then
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out infra/keys/jwt-private.pem
fi
openssl rsa -pubout -in infra/keys/jwt-private.pem -out infra/keys/jwt-public.pem 2>/dev/null
chmod 644 infra/keys/jwt-private.pem infra/keys/jwt-public.pem
chmod 777 backups

if [ ! -f .env ]; then
  step "Creating .env with fresh random secrets"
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

step "Installed development tools"
printf '  git:    %s\n' "$(git --version)"
printf '  node:   %s\n' "$(node --version)"
printf '  npm:    %s\n' "$(npm --version)"
printf '  python: %s\n' "$(python3 --version 2>&1)"
printf '  uv:     %s\n' "$(uv --version 2>&1)"
printf '  gh:     %s\n' "$(gh --version 2>/dev/null | head -n 1)"
printf '  opencode: %s\n' "$(opencode --version 2>/dev/null || echo 'not installed')"
printf '  docker: %s\n' "$(docker --version)"
printf '  repo:   %s\n' "$REPO_DIR"

if [ "$NO_STACK" = "1" ]; then
  step "Skipping Docker stack start (--no-stack)"
  echo "Start the stack later from $REPO_DIR with: ./scripts/bootstrap.sh"
  echo "Start OpenCode from $REPO_DIR with: opencode"
  exit 0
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
printf 'OpenCode: cd %s && opencode\n' "$REPO_DIR"
printf 'SSH tunnel from your laptop:\n'
echo '  ssh -i "D:/my/dev/keys/neatsprint-test.pem" -N -L 3000:127.0.0.1:3000 -L 8000:127.0.0.1:8000 -L 8025:127.0.0.1:8025 -L 8089:127.0.0.1:8089 -L 9001:127.0.0.1:9001 ubuntu@<EC2_PUBLIC_IP>'
echo 'Then open http://localhost:3000 and API http://localhost:8000/api/v1'
