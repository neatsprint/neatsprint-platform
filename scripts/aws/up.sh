#!/usr/bin/env bash
# Create, start and provision the ephemeral NeatSprint AWS EC2 test host.
# Bash twin of up.ps1 for Linux, macOS, WSL and Git Bash.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PROFILE="${AWS_PROFILE:-personal}"
REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-ap-south-1}}"
NAME="${NEATSPRINT_EC2_NAME:-neatsprint-test}"
KEY_NAME="${NEATSPRINT_KEY_NAME:-neatsprint-test}"
INSTANCE_TYPE="${NEATSPRINT_INSTANCE_TYPE:-t4g.small}"
VOLUME_SIZE="${NEATSPRINT_VOLUME_SIZE:-30}"
REF="${NEATSPRINT_REF:-main}"
SKIP_SETUP=0

usage() {
  cat <<'EOF'
Usage: up.sh [options]

Creates, starts and provisions the ephemeral NeatSprint EC2 test host.
Reuses an existing non-terminated instance tagged Name=<name>, starting it
if stopped, refreshing the SSH ingress rule for your current IP and running
scripts/aws/remote-setup.sh over SSH. If no instance exists it creates the
default VPC/subnet (if needed), an Ubuntu 24.04 ARM64 t4g.small instance with
a 30 GB gp3 volume, a key pair and an SSH-only security group.

Options:
  --profile NAME        AWS CLI profile (default: $AWS_PROFILE or personal)
  --region NAME         AWS region (default: $AWS_REGION or ap-south-1)
  --name NAME           Instance/security-group Name tag (default: neatsprint-test)
  --key-name NAME       AWS key pair name (default: neatsprint-test)
  --instance-type TYPE  EC2 instance type (default: t4g.small)
  --volume-size GB      Root EBS size in GB (default: 30)
  --ref REF             Git branch, tag or commit to deploy (default: main)
  --skip-setup          Only ensure the host is running; skip stack provisioning
  -h, --help            Show this help

Environment overrides: AWS_PROFILE, AWS_REGION, NEATSPRINT_EC2_NAME,
NEATSPRINT_KEY_NAME, NEATSPRINT_KEY_PATH, NEATSPRINT_INSTANCE_TYPE,
NEATSPRINT_VOLUME_SIZE, NEATSPRINT_REF.

Examples:
  ./scripts/aws/up.sh
  ./scripts/aws/up.sh --profile personal --region ap-south-1
  ./scripts/aws/up.sh --instance-type t4g.medium --ref main
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --profile) PROFILE="${2:?--profile needs a value}"; shift 2 ;;
    --region) REGION="${2:?--region needs a value}"; shift 2 ;;
    --name) NAME="${2:?--name needs a value}"; shift 2 ;;
    --key-name) KEY_NAME="${2:?--key-name needs a value}"; shift 2 ;;
    --instance-type) INSTANCE_TYPE="${2:?--instance-type needs a value}"; shift 2 ;;
    --volume-size) VOLUME_SIZE="${2:?--volume-size needs a value}"; shift 2 ;;
    --ref) REF="${2:?--ref needs a value}"; shift 2 ;;
    --skip-setup) SKIP_SETUP=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

step() { printf '\033[36m==> %s\033[0m\n' "$1"; }

for tool in ssh ssh-keygen base64 curl; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: '$tool' is not installed or not on PATH." >&2; exit 1; }
done

# Git Bash on Windows does not always resolve extensionless "aws" to aws.exe.
AWS_BIN="${AWS_BIN:-aws}"
if ! command -v "$AWS_BIN" >/dev/null 2>&1 && command -v aws.exe >/dev/null 2>&1; then
  AWS_BIN="aws.exe"
fi
command -v "$AWS_BIN" >/dev/null 2>&1 || { echo "ERROR: 'aws' is not installed or not on PATH." >&2; exit 1; }

awsr() { "$AWS_BIN" --profile "$PROFILE" --region "$REGION" "$@"; }

if ! awsr sts get-caller-identity >/dev/null 2>&1; then
  echo "ERROR: AWS profile '$PROFILE' is not usable. Check 'aws configure --profile $PROFILE' / 'aws sso login --profile $PROFILE'." >&2
  exit 1
fi
step "AWS profile '$PROFILE', region '$REGION'"

key_path_for() {
  if [ -n "${NEATSPRINT_KEY_PATH:-}" ]; then
    printf '%s' "$NEATSPRINT_KEY_PATH"
    return 0
  fi
  if [ -n "${NEATSPRINT_KEY_DIR:-}" ]; then
    printf '%s/%s.pem' "$NEATSPRINT_KEY_DIR" "$1"
    return 0
  fi
  local base="$HOME"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      # In Git Bash on Windows prefer the shared key directory, then fall back to the
      # Windows user profile so the same .pem is shared with up.ps1/down.ps1 and OpenSSH.
      if command -v cygpath >/dev/null 2>&1; then
        local win_keys
        win_keys="$(cygpath -u 'D:\my\dev\keys' 2>/dev/null || true)"
        if [ -n "$win_keys" ] && [ -d "$win_keys" ]; then
          printf '%s/%s.pem' "$win_keys" "$1"
          return 0
        fi
        if [ -n "${USERPROFILE:-}" ]; then
          base="$(cygpath -u "$USERPROFILE")"
        fi
      fi
      ;;
  esac
  printf '%s/.ssh/%s.pem' "$base" "$1"
}

test_local_key() {
  [ -f "$1" ] && ssh-keygen -y -f "$1" >/dev/null 2>&1
}

aws_has_key() {
  awsr ec2 describe-key-pairs --key-names "$1" --output json >/dev/null 2>&1
}

get_my_ip() {
  local ip
  ip="$(curl -fsS --max-time 15 https://checkip.amazonaws.com | tr -d '[:space:]')"
  if ! printf '%s' "$ip" | grep -Eq '^[0-9]{1,3}(\.[0-9]{1,3}){3}$'; then
    echo "ERROR: could not determine your public IP address (got '$ip')." >&2
    return 1
  fi
  printf '%s' "$ip"
}

get_public_ip() {
  local id="$1" ip i=0
  while [ "$i" -lt 30 ]; do
    ip="$(awsr ec2 describe-instances --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].PublicIpAddress' --output text | tr -d '\r\n')"
    if [ -n "$ip" ] && [ "$ip" != "None" ]; then
      printf '%s' "$ip"
      return 0
    fi
    i=$((i + 1))
    sleep 2
  done
  echo "ERROR: instance $id has no public IP address." >&2
  return 1
}

ensure_key_pair() {
  local key_name="$1" key_path="$2" pub_file pem
  local aws_has=0 local_valid=0
  if aws_has_key "$key_name"; then aws_has=1; fi
  if test_local_key "$key_path"; then local_valid=1; fi

  if [ "$aws_has" = 1 ] && [ "$local_valid" = 1 ]; then
    step "Reusing AWS key pair '$key_name' ($key_path)"
    return 0
  fi
  if [ "$aws_has" = 1 ] && [ "$local_valid" = 0 ]; then
    echo "ERROR: AWS key pair '$key_name' already exists, but local private key '$key_path' is missing or invalid." >&2
    echo "       Restore the matching private key, or rerun with a new --key-name (e.g. neatsprint-test-2)." >&2
    exit 1
  fi

  mkdir -p "$(dirname "$key_path")"
  if [ "$local_valid" = 1 ]; then
    step "Importing existing local key $key_path as AWS key pair '$key_name'"
    pub_file="$(mktemp)"
    if ! ssh-keygen -y -f "$key_path" > "$pub_file"; then
      rm -f "$pub_file"
      echo "ERROR: ssh-keygen could not read $key_path" >&2
      exit 1
    fi
    awsr ec2 import-key-pair --key-name "$key_name" --public-key-material "fileb://$pub_file" --output json >/dev/null
    rm -f "$pub_file"
    return 0
  fi

  step "Creating AWS key pair '$key_name' -> $key_path"
  pem="$(awsr ec2 create-key-pair --key-name "$key_name" --query KeyMaterial --output text)"
  if [ -e "$key_path" ]; then chmod u+w "$key_path" 2>/dev/null || true; fi
  (umask 077; printf '%s\n' "$pem" > "$key_path")
  chmod 600 "$key_path"
  if ! test_local_key "$key_path"; then
    echo "ERROR: saved private key failed validation: $key_path" >&2
    exit 1
  fi
}

# Keep the dedicated security group's SSH ingress restricted to the caller's current IP.
update_ssh_rule() {
  local sg_id="$1" my_ip="$2" cidr c old4 old6
  cidr="$my_ip/32"

  old4="$(awsr ec2 describe-security-groups --group-ids "$sg_id" \
    --query 'SecurityGroups[0].IpPermissions[?FromPort==`22`].IpRanges[].CidrIp' --output text \
    | tr -d '\r' | tr '\t' '\n' | grep -v '^None$' || true)"
  old6="$(awsr ec2 describe-security-groups --group-ids "$sg_id" \
    --query 'SecurityGroups[0].IpPermissions[?FromPort==`22`].Ipv6Ranges[].CidrIpv6' --output text \
    | tr -d '\r' | tr '\t' '\n' | grep -v '^None$' || true)"

  for c in $old4; do
    if [ "$c" != "$cidr" ]; then
      awsr ec2 revoke-security-group-ingress --group-id "$sg_id" --protocol tcp --port 22 --cidr "$c" >/dev/null
    fi
  done
  for c in $old6; do
    awsr ec2 revoke-security-group-ingress --group-id "$sg_id" \
      --ip-permissions "[{\"IpProtocol\":\"tcp\",\"FromPort\":22,\"ToPort\":22,\"Ipv6Ranges\":[{\"CidrIpv6\":\"$c\"}]}]" >/dev/null
  done

  if ! printf '%s\n' "$old4" | grep -qx "$cidr"; then
    awsr ec2 authorize-security-group-ingress --group-id "$sg_id" --protocol tcp --port 22 --cidr "$cidr" >/dev/null
  fi
}

wait_for_ssh() {
  local ip="$1" key="$2" i=0
  ssh-keygen -R "$ip" >/dev/null 2>&1 || true
  while [ "$i" -lt 40 ]; do
    if ssh -n -T -i "$key" -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=5 \
      -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR "ubuntu@$ip" true >/dev/null 2>&1; then
      return 0
    fi
    i=$((i + 1))
    sleep 6
  done
  return 1
}

run_remote_setup() {
  local ip="$1" key="$2" ref="$3" remote="$SCRIPT_DIR/remote-setup.sh" b64
  [ -f "$remote" ] || { echo "ERROR: missing $remote" >&2; return 1; }
  case "$ref" in
    *[!A-Za-z0-9._/-]*) echo "ERROR: invalid --ref value '$ref'." >&2; return 1 ;;
  esac
  b64="$(base64 < "$remote" | tr -d '\r\n')"
  step "Provisioning the NeatSprint stack on $ip (first build takes several minutes)"
  ssh -n -T -i "$key" -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new \
    -o ServerAliveInterval=30 -o ServerAliveCountMax=10 "ubuntu@$ip" \
    "echo $b64 | base64 -d > /tmp/neatsprint-remote-setup.sh && bash /tmp/neatsprint-remote-setup.sh --ref $ref"
}

KEY_PATH="$(key_path_for "$KEY_NAME")"
INSTANCE_ID=""
INSTANCE_STATE=""
PUBLIC_IP=""
SG_ID=""

TAB="$(printf '\t')"
INSTANCE_LINE="$(awsr ec2 describe-instances \
  --filters "Name=tag:Name,Values=$NAME" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].[InstanceId,State.Name,KeyName,PublicIpAddress,LaunchTime]' \
  --output text 2>/dev/null | tr -d '\r' || true)"

if [ -n "$INSTANCE_LINE" ]; then
  COUNT="$(printf '%s\n' "$INSTANCE_LINE" | grep -c . || true)"
  INSTANCE_LINE="$(printf '%s\n' "$INSTANCE_LINE" | sort -t "$TAB" -k5,5 | tail -n 1)"
  IFS="$TAB" read -r INSTANCE_ID INSTANCE_STATE INSTANCE_KEY _INSTANCE_IP _INSTANCE_LAUNCH <<EOF
$INSTANCE_LINE
EOF
  if [ "${COUNT:-0}" -gt 1 ]; then
    echo "WARNING: found $COUNT active '$NAME' instances; using newest $INSTANCE_ID." >&2
  fi
  if [ -z "${NEATSPRINT_KEY_PATH:-}" ]; then
    KEY_NAME="$INSTANCE_KEY"
    KEY_PATH="$(key_path_for "$KEY_NAME")"
  fi
  step "Found existing instance $INSTANCE_ID ($INSTANCE_STATE)"

  if [ "$INSTANCE_STATE" = "stopping" ]; then
    step "Waiting for $INSTANCE_ID to finish stopping"
    awsr ec2 wait instance-stopped --instance-ids "$INSTANCE_ID"
    INSTANCE_STATE="stopped"
  fi
  if [ "$INSTANCE_STATE" = "stopped" ]; then
    step "Starting instance $INSTANCE_ID"
    awsr ec2 start-instances --instance-ids "$INSTANCE_ID" >/dev/null
    INSTANCE_STATE="pending"
  fi
  if [ "$INSTANCE_STATE" != "running" ]; then
    awsr ec2 wait instance-running --instance-ids "$INSTANCE_ID"
  fi

  PUBLIC_IP="$(get_public_ip "$INSTANCE_ID")"
  SG_ID="$(awsr ec2 describe-instances --instance-ids "$INSTANCE_ID" \
    --query 'Reservations[0].Instances[0].SecurityGroups[0].GroupId' --output text | tr -d '\r\n')"
  MY_IP="$(get_my_ip)"
  update_ssh_rule "$SG_ID" "$MY_IP"
  step "SSH ingress on $SG_ID restricted to $MY_IP/32"
else
  step "No active '$NAME' instance; provisioning a new host"
  MY_IP="$(get_my_ip)"

  VPC_ID="$(awsr ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text | tr -d '\r\n')"
  if [ -z "$VPC_ID" ] || [ "$VPC_ID" = "None" ]; then
    step "Creating the default VPC"
    awsr ec2 create-default-vpc --output json >/dev/null
    i=0
    while [ "$i" -lt 15 ]; do
      VPC_ID="$(awsr ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text | tr -d '\r\n')"
      if [ -n "$VPC_ID" ] && [ "$VPC_ID" != "None" ]; then break; fi
      i=$((i + 1))
      sleep 2
    done
  fi
  [ -n "$VPC_ID" ] && [ "$VPC_ID" != "None" ] || { echo "ERROR: no default VPC is available." >&2; exit 1; }

  SUBNET_ID=""
  i=0
  while [ "$i" -lt 15 ]; do
    SUBNET_ID="$(awsr ec2 describe-subnets \
      --filters "Name=vpc-id,Values=$VPC_ID" "Name=default-for-az,Values=true" \
      --query 'Subnets[0].SubnetId' --output text | tr -d '\r\n')"
    if [ -n "$SUBNET_ID" ] && [ "$SUBNET_ID" != "None" ]; then break; fi
    i=$((i + 1))
    sleep 2
  done
  [ -n "$SUBNET_ID" ] && [ "$SUBNET_ID" != "None" ] || { echo "ERROR: no default subnet found in VPC $VPC_ID." >&2; exit 1; }

  AMI_ID="$(awsr ec2 describe-images --owners 099720109477 \
    --filters "Name=name,Values=ubuntu/images/hvm-ssd*/ubuntu-noble-24.04-arm64-server-*" "Name=state,Values=available" \
    --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text | tr -d '\r\n')"
  [ -n "$AMI_ID" ] && [ "$AMI_ID" != "None" ] || { echo "ERROR: could not find an Ubuntu 24.04 ARM64 AMI." >&2; exit 1; }

  ensure_key_pair "$KEY_NAME" "$KEY_PATH"

  SG_ID="$(awsr ec2 describe-security-groups \
    --filters "Name=group-name,Values=$NAME" "Name=vpc-id,Values=$VPC_ID" \
    --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null | tr -d '\r\n' || true)"
  if [ -z "$SG_ID" ] || [ "$SG_ID" = "None" ]; then
    step "Creating security group '$NAME' (SSH only)"
    SG_ID="$(awsr ec2 create-security-group --group-name "$NAME" \
      --description "NeatSprint test host (SSH only)" --vpc-id "$VPC_ID" \
      --query GroupId --output text | tr -d '\r\n')"
  else
    step "Reusing security group '$NAME' ($SG_ID)"
  fi
  update_ssh_rule "$SG_ID" "$MY_IP"

  step "Launching $INSTANCE_TYPE ($AMI_ID) in $REGION, SSH from $MY_IP/32"
  INSTANCE_ID="$(awsr ec2 run-instances \
    --image-id "$AMI_ID" \
    --instance-type "$INSTANCE_TYPE" \
    --key-name "$KEY_NAME" \
    --security-group-ids "$SG_ID" \
    --subnet-id "$SUBNET_ID" \
    --associate-public-ip-address \
    --metadata-options "HttpEndpoint=enabled,HttpTokens=required" \
    --block-device-mappings "[{\"DeviceName\":\"/dev/sda1\",\"Ebs\":{\"VolumeSize\":$VOLUME_SIZE,\"VolumeType\":\"gp3\",\"DeleteOnTermination\":true}}]" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" "ResourceType=volume,Tags=[{Key=Name,Value=$NAME}]" \
    --query 'Instances[0].InstanceId' --output text | tr -d '\r\n')"
  awsr ec2 wait instance-running --instance-ids "$INSTANCE_ID"
  PUBLIC_IP="$(get_public_ip "$INSTANCE_ID")"
fi

if [ "$SKIP_SETUP" = "1" ]; then
  printf 'Skipping stack setup (--skip-setup).\n'
else
  if ! test_local_key "$KEY_PATH"; then
    echo "ERROR: private key '$KEY_PATH' is missing or invalid for AWS key pair '$KEY_NAME'." >&2
    echo "       Restore the matching key or use a new --key-name." >&2
    exit 1
  fi
  if ! wait_for_ssh "$PUBLIC_IP" "$KEY_PATH"; then
    echo "ERROR: SSH did not become reachable on $PUBLIC_IP (key $KEY_PATH)." >&2
    exit 1
  fi
  run_remote_setup "$PUBLIC_IP" "$KEY_PATH" "$REF"
fi

printf '\n\033[32mNeatSprint test host is ready.\033[0m\n'
printf '  Instance : %s\n' "$INSTANCE_ID"
printf '  Public IP: %s\n' "$PUBLIC_IP"
printf '  SSH      : ssh -i "%s" ubuntu@%s\n' "$KEY_PATH" "$PUBLIC_IP"
printf '  Tunnel   :\n'
printf '    ssh -i "%s" -N -L 3000:127.0.0.1:3000 -L 8000:127.0.0.1:8000 -L 8025:127.0.0.1:8025 -L 8089:127.0.0.1:8089 -L 9001:127.0.0.1:9001 ubuntu@%s\n' "$KEY_PATH" "$PUBLIC_IP"
printf '  Web      : http://localhost:3000\n'
printf '  API      : http://localhost:8000/api/v1\n'
