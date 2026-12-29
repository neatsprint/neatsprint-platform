#!/usr/bin/env bash
# Terminate the ephemeral NeatSprint AWS EC2 test host and verify cleanup.
# Bash twin of down.ps1 for Linux, macOS, WSL and Git Bash.
set -euo pipefail

PROFILE="${AWS_PROFILE:-personal}"
REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-ap-south-1}}"
NAME="${NEATSPRINT_EC2_NAME:-neatsprint-test}"
KEY_NAME="${NEATSPRINT_KEY_NAME:-neatsprint-test}"
FORCE=0
DELETE_SG=0
DELETE_KEY=0

usage() {
  cat <<'EOF'
Usage: down.sh [options]

Terminates every non-terminated instance tagged Name=<name>, waits for
termination, and verifies its attached EBS volumes were deleted. Other
resources (security group, key pair, local .pem) are kept unless requested.

Options:
  --profile NAME             AWS CLI profile (default: $AWS_PROFILE or personal)
  --region NAME              AWS region (default: $AWS_REGION or ap-south-1)
  --name NAME                Instance/security-group Name tag (default: neatsprint-test)
  --key-name NAME            AWS key pair name (default: neatsprint-test)
  -y, --yes, --force         Skip the confirmation prompt
  --delete-security-group    Also delete security group(s) named <name>
  --delete-key-pair          Also delete the AWS key pair <key-name> (local .pem kept)
  -h, --help                 Show this help

Environment overrides: AWS_PROFILE, AWS_REGION, NEATSPRINT_EC2_NAME,
NEATSPRINT_KEY_NAME.

Examples:
  ./scripts/aws/down.sh
  ./scripts/aws/down.sh --yes
  ./scripts/aws/down.sh --yes --delete-security-group --delete-key-pair
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --profile) PROFILE="${2:?--profile needs a value}"; shift 2 ;;
    --region) REGION="${2:?--region needs a value}"; shift 2 ;;
    --name) NAME="${2:?--name needs a value}"; shift 2 ;;
    --key-name) KEY_NAME="${2:?--key-name needs a value}"; shift 2 ;;
    -y|--yes|--force) FORCE=1; shift ;;
    --delete-security-group) DELETE_SG=1; shift ;;
    --delete-key-pair) DELETE_KEY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

step() { printf '\033[36m==> %s\033[0m\n' "$1"; }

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

aws_has_key() {
  awsr ec2 describe-key-pairs --key-names "$1" --output json >/dev/null 2>&1
}

TAB="$(printf '\t')"
INSTANCE_LINES="$(awsr ec2 describe-instances \
  --filters "Name=tag:Name,Values=$NAME" "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query 'Reservations[].Instances[].[InstanceId,State.Name,InstanceType,PublicIpAddress]' \
  --output text 2>/dev/null | tr -d '\r' || true)"

if [ -z "$INSTANCE_LINES" ]; then
  printf 'No active instance tagged Name=%s found.\n' "$NAME"
else
  INSTANCE_IDS=""
  VOLUME_IDS=""
  FOUND=0
  while IFS="$TAB" read -r id state itype ip; do
    [ -n "$id" ] || continue
    [ "$id" = "None" ] && continue
    FOUND=$((FOUND + 1))
    printf '  %s  %s  %s  %s\n' "$id" "$state" "$itype" "$ip"
    INSTANCE_IDS="$INSTANCE_IDS $id"
    vols="$(awsr ec2 describe-instances --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].BlockDeviceMappings[].Ebs.VolumeId' \
      --output text | tr -d '\r' | tr '\t' '\n')"
    for v in $vols; do
      [ "$v" = "None" ] || VOLUME_IDS="$VOLUME_IDS $v"
    done
  done <<EOF
$INSTANCE_LINES
EOF

  if [ "$FOUND" -gt 0 ]; then
    if [ "$FORCE" != "1" ]; then
      printf "Type 'yes' to terminate the instance(s) above and delete their EBS volumes: "
      answer=""
      read -r answer || true
      case "$answer" in
        y|Y|yes|YES) ;;
        *) echo "Aborted."; exit 0 ;;
      esac
    fi

    step "Terminating$INSTANCE_IDS"
    # shellcheck disable=SC2086
    awsr ec2 terminate-instances --instance-ids $INSTANCE_IDS >/dev/null

    for id in $INSTANCE_IDS; do
      awsr ec2 wait instance-terminated --instance-ids "$id"
      state="$(awsr ec2 describe-instances --instance-ids "$id" \
        --query 'Reservations[0].Instances[0].State.Name' --output text | tr -d '\r')"
      if [ "$state" != "terminated" ]; then
        echo "ERROR: instance $id is in state '$state', expected 'terminated'." >&2
        exit 1
      fi
      printf '  terminated %s\n' "$id"
    done

    LEFTOVER=""
    for v in $VOLUME_IDS; do
      exists=1
      i=0
      while [ "$i" -lt 12 ]; do
        if ! awsr ec2 describe-volumes --volume-ids "$v" >/dev/null 2>&1; then
          exists=0
          break
        fi
        i=$((i + 1))
        sleep 3
      done
      [ "$exists" = "1" ] && LEFTOVER="$LEFTOVER $v"
    done
    if [ -n "$LEFTOVER" ]; then
      echo "WARNING: these EBS volumes still exist; delete them manually to stop billing:$LEFTOVER" >&2
      echo "  aws ec2 delete-volume --profile $PROFILE --region $REGION --volume-id <id>" >&2
    elif [ -n "$VOLUME_IDS" ]; then
      # shellcheck disable=SC2086
      printf '  EBS volumes verified deleted:%s\n' "$VOLUME_IDS"
    fi
  fi
fi

if [ "$DELETE_SG" = "1" ]; then
  step "Deleting security group(s) named '$NAME'"
  SGS="$(awsr ec2 describe-security-groups --filters "Name=group-name,Values=$NAME" \
    --query 'SecurityGroups[].GroupId' --output text 2>/dev/null | tr -d '\r' | tr '\t' '\n' || true)"
  DELETED_ANY=0
  for sg in $SGS; do
    [ -n "$sg" ] || continue
    [ "$sg" = "None" ] && continue
    DELETED_ANY=1
    deleted=0
    i=0
    while [ "$i" -lt 8 ]; do
      if awsr ec2 delete-security-group --group-id "$sg" >/dev/null 2>&1; then
        deleted=1
        break
      fi
      i=$((i + 1))
      sleep 5
    done
    if [ "$deleted" = "1" ]; then
      printf '  deleted security group %s\n' "$sg"
    else
      echo "WARNING: could not delete security group $sg (still in use?)" >&2
    fi
  done
  [ "$DELETED_ANY" = "1" ] || printf "  No security group named '%s' found.\n" "$NAME"
fi

if [ "$DELETE_KEY" = "1" ]; then
  step "Deleting AWS key pair '$KEY_NAME'"
  if aws_has_key "$KEY_NAME"; then
    awsr ec2 delete-key-pair --key-name "$KEY_NAME" >/dev/null
    printf "  deleted AWS key pair '%s' (local private key kept at %s/%s.pem)\n" "$KEY_NAME" "${NEATSPRINT_KEY_DIR:-$HOME/.ssh}" "$KEY_NAME"
  else
    printf "  No AWS key pair named '%s' found.\n" "$KEY_NAME"
  fi
fi

printf '\n\033[32mTeardown complete.\033[0m\n'
