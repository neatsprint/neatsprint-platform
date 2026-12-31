# Remove / Restore NeatSprint Local Development

Owner runbook for the cleanup/re-setup scripts kept in `D:\my\dev\ns` (and in the repo under
`scripts/agent/`). These scripts remove or recreate **this machine's development environment
only**; GitHub repositories and all AWS cloud resources (S3, CloudFront, Route53, ACM) stay
untouched.

## Files to keep in `D:\my\dev\ns`

| File | Purpose |
| :--- | :--- |
| `Remove-NeatSprintDev.ps1` | Backs up local env/keys encrypted, removes NeatSprint workspaces and Docker resources. |
| `Restore-NeatSprintDev.ps1` | Restores both workspaces, submodules, env/keys and agent workspace ACL/owner from the encrypted backup. |
| `NsAgentCommon.ps1` | Shared helpers (AES/HMAC encrypted backup, secret discovery, ACL/owner helpers). |

## What is removed vs kept

**Removed**
- `D:\my\dev\neatsprint-platform` and `D:\agent\neatsprint-platform` (all local files, private
  submodule checkouts, `.env`/keys after backup, build caches inside the workspaces).
- NeatSprint Docker resources: containers, networks and volumes labelled
  `com.docker.compose.project=neatsprint` and images named `neatsprint*` / `ghcr.io/neatsprint/*`.
  Shared base images and unrelated containers/volumes are untouched.

**Kept**
- `aiagent` Windows account and profile (including its OpenCode auth/config and
  `C:\Users\aiagent\.aws` scoped deploy profile).
- `D:\agent\tools` and `D:\agent\acl-backups`.
- Installed tools (Git, GitHub CLI, Node/nvm, Python/uv, Rust, Docker, AWS CLI, OpenCode).
- Owner GitHub, OpenCode and AWS admin (`personal`) profiles — no re-login needed.
- `D:\my\dev\ns` scripts and `D:\my\dev\ns\backups` encrypted backup.
- GitHub repositories and all AWS resources.

OpenCode session/config profiles are preserved on purpose (per owner decision) so you do not need
to sign in again. The repo workspaces and their env/key files are removed.

## Encrypted backup

`Remove-NeatSprintDev.ps1` collects local secret files from the workspaces before deleting them:

- `.env`, `.env.staging`, `.env.local`, `.env.production`, `.env.development` at the repo root
- `infra/keys/*` (except `.gitkeep`)
- `services/neatsprint-desktop/keys/*`
- `services/*/.env` or `services/*/.env.local` if present

It asks for an encryption password (minimum 12 characters, entered twice), then writes
`D:\my\dev\ns\backups\neatsprint-local-secrets-<timestamp>.nsenc` (AES-256-CBC + HMAC-SHA256 with
PBKDF2-HMAC-SHA256, 200,000 iterations). The plaintext files are never written to the backup; the
password is not stored. **Remember the password** — without it the backup cannot be decrypted.

## Remove today

1. Close OpenCode and any terminal whose current directory is inside `D:\my\dev\neatsprint-platform`
   or `D:\agent\neatsprint-platform` (locked files can prevent deletion).
2. Preview:

   ```powershell
   cd D:\my\dev\ns
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Remove-NeatSprintDev.ps1 -DryRun
   ```

3. Run for real from `D:\my\dev\ns`, type `REMOVE` at the confirmation prompt, and set a backup
   password:

   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Remove-NeatSprintDev.ps1
   ```

Useful switches: `-SkipDocker`, `-SkipBackup`, `-Force` (skip the `REMOVE` prompt), or
`-WorkspacePaths` / `-BackupDir` for non-default paths.

## Restore whenever needed

Run from `D:\my\dev\ns` in an **elevated PowerShell** (Run as Administrator), because it sets the
`aiagent` workspace owner/ACL and reads the encrypted backup:

```powershell
cd D:\my\dev\ns
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Restore-NeatSprintDev.ps1
```

It prompts for the backup encryption password, clones
`https://github.com/neatsprint/neatsprint-platform.git` into both `D:\my\dev\neatsprint-platform`
and `D:\agent\neatsprint-platform`, initializes public/private submodules using the preserved
GitHub credentials, restores the env/key files, refreshes
`D:\agent\tools\agent-shell.ps1`, and sets `aiagent` ownership/ACLs on the agent workspace.

Options:
- `-Bootstrap` — also run `scripts\bootstrap.ps1` with `pwsh` (starts/builds the Docker stack;
  needs Docker Desktop running).
- `-SkipPrivateSubmodules` — skip `neatsprint-docs`/`-website`/`-blogs` initialization.
- `-SkipAgentWorkspace` — restore only `D:\my\dev\neatsprint-platform`.
- `-BackupFile <path>` — restore from a specific `.nsenc` file instead of the newest.
- `-DryRun` — show the plan without changes.

After restore, open a new owner shell in `D:\my\dev\neatsprint-platform`, and for agent work run
`D:\my\dev\neatsprint-platform\scripts\agent\Start-AgentSession.ps1`.
