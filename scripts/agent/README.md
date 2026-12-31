# Isolated Agent Account Setup (Windows)

Owner runbook for `IMP-AIO-03`: run the AI agent under a separate local Windows
standard user (`aiagent`) so it cannot read the owner's profile, `~/.aws`, admin AWS
profile or existing checkout, while it gets only the workspace and a scoped AWS deploy profile.

You do **not** need to use `aiagent` as your daily Windows login. You stay in your normal
account; the scripts start the agent process under the agent account with `runas` and its password.
The only time you might log in as the agent account is as a fallback if `runas` cannot open a
visible window on your setup.

The current OpenCode session lives in the owner's profile. After setup, open a new session from
the agent account; the repo state, plan, instructions and conversation log are on disk/GitHub.

For removing and re-creating the local development environment (scripts kept in `D:\my\dev\ns`,
encrypted env/key backup, Docker cleanup and restore), see
[`CLEANUP_RESTORE.md`](CLEANUP_RESTORE.md).

## Files

| File | Purpose |
| :--- | :--- |
| `New-AgentAccount.ps1` | Elevated setup: creates `aiagent`, tools, workspace and ACLs; denies the agent access to owner paths and backs up those ACLs. |
| `Start-AgentSession.ps1` | Owner launcher: prompts for the agent password via `runas` and opens the isolated PowerShell/agent shell. |
| `agent-shell.ps1` | Copied to `D:\agent\tools\agent-shell.ps1`; sets PATH/profile/workspace for the agent shell. |
| `New-AgentAwsDeployIdentity.ps1` | Elevated: uses your admin AWS profile to create/update `neatsprint-deploy` IAM user/policy and write its scoped credentials into the agent profile (secret never printed). |
| `aws-deploy-policy.json` | Least-privilege policy: only the two site buckets and two CloudFront distributions. |
| `Undo-AgentIsolation.ps1` | Elevated: restores the ACL backup made by `New-AgentAccount.ps1`. |

## 1. Create the agent account (elevated, owner account)

Open **PowerShell as Administrator** in the platform repo root and run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\agent\New-AgentAccount.ps1
```

- It prompts for a password for `aiagent` (via `Get-Credential`). Use a strong password
  from your password manager; the script does not store it.
- Preview only: add `-DryRun` to print the planned actions without changes.
- Default deny paths: `D:\my\dev`, legacy `C:\my\dev`, and your user profile `C:\Users\<you>`.
  Pass `-DenyPaths` to add other owner locations that hold secrets.
- It copies `OpenCode Desktop`, `AWS CLI v2`, `uv.exe`, portable PowerShell 7 (when found on the
  machine) and `agent-shell.ps1` into `D:\agent\tools`, creates `D:\agent\neatsprint-platform`
  (initially empty), and sets explicit ACLs. It does **not** copy your `.env`, browser data,
  GitHub login, OpenCode auth or `.aws`.

## 2. Open the agent shell

From your normal account in the repo root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\agent\Start-AgentSession.ps1
```

Enter the `aiagent` password at the `runas` prompt. A new PowerShell window opens in
`D:\agent\neatsprint-platform` as `aiagent`. The launcher uses portable PowerShell 7 at
`D:\agent\tools\pwsh\pwsh.exe` when it exists, and falls back to Windows PowerShell 5.1
(`powershell.exe`) otherwise. Override the shell with `-ShellExe` if needed (keep the path free of
spaces so `runas` parses it), for example:

```powershell
.\scripts\agent\Start-AgentSession.ps1 -ShellExe D:\agent\tools\pwsh\pwsh.exe
```

Changing PowerShell 7 to be your default terminal/profile for the owner account does **not** change
the agent shell: `runas` starts the executable named by the launcher inside the agent account, and a
Store-installed PowerShell 7 alias usually only exists in your own profile.

Add `-OpenCode` to that command (`.\scripts\agent\Start-AgentSession.ps1 -OpenCode`) to also launch
the OpenCode desktop app copied for the agent account once the first-time setup below is done.

If a window does not open or shows the wrong profile, sign out and sign in once as
`aiagent` (this creates its profile and confirms everything), then use the account
normally for the agent session. You can still keep using your normal account for everything else.

## 3. First-time setup inside the agent shell

In the new agent PowerShell window:

```powershell
whoami
git clone https://github.com/neatsprint/neatsprint-platform.git .
Copy-Item .env.example .env          # dev-only values; never put admin/prod secrets here
git config user.name  "AI Agent"
git config user.email "<agent identity email>"
& 'D:\agent\tools\ai.opencode.desktop\OpenCode.exe'
```

- **OpenCode** starts in the agent profile with its own settings and login. Sign in to the
  provider you use for OpenCode Go in that window (first run only). If the copied desktop app
  fails to start, install OpenCode inside the agent account; do not reuse your personal profile
  or copy `auth.json`/browser logins.
- **GitHub**: the public clone needs no credentials. Configure the agent's own GitHub identity
  (`gh auth login` / PAT) when you are ready to push branches and open PRs; do not copy your
  personal GitHub token into the agent account. Private design submodules (`neatsprint-docs`,
  `neatsprint-website`, `neatsprint-blogs`) need access for that identity if the agent should
  edit them (`IMP-AIO-04`).
- **`.env`**: create a fresh dev-only file from `.env.example` if the agent needs local stack
  commands. Do not copy your existing `.env` if it contains shared/production secrets.
- **Docker**: not granted to the agent account by default (Docker access is effectively
  privileged on Windows). Run local Compose/E2E as the owner or on the test host; lint/unit tests
  work without Docker.

Verify isolation before configuring AWS:

```powershell
Test-Path D:\my\dev\neatsprint-platform\.env      # expected False (access denied)
Test-Path C:\Users\admin\.aws\credentials         # expected False (access denied; use your owner profile path)
Test-Path D:\agent\neatsprint-platform           # expected True
```

### Troubleshooting git ownership

If git in the agent shell reports `detected dubious ownership in repository at 'D:/agent/neatsprint-platform'`
(setups run before the ownership handover fix), either run this inside the agent shell:

```powershell
git config --global --add safe.directory D:/agent/neatsprint-platform
git config user.name  "AI Agent"
git config user.email "<agent identity email>"
```

or from an elevated owner PowerShell set the workspace owner and reopen the agent shell:

```powershell
icacls "D:\agent\neatsprint-platform" /setowner "$env:COMPUTERNAME\aiagent"
```

`New-AgentAccount.ps1` now sets the workspace owner to `aiagent` on new setups, and
`agent-shell.ps1` adds the safe.directory fallback automatically if the owner still differs.

### OpenCode says port 28894 is already in use

Your owner account's OpenCode service uses port `28894`; the copied OpenCode Desktop app in the
agent account normally starts its own managed service on the same port. `agent-shell.ps1` now
sets the agent profile's OpenCode service port to `28895` at shell startup using the bundled CLI.
If you launched OpenCode outside the agent shell or still see the error, run this in the agent
shell, then close and reopen OpenCode:

```powershell
& 'D:\agent\tools\ai.opencode.desktop\resources\opencode-cli.exe' service set port 28895
```

If `28895` is also taken, choose another free port (for example `28896`) and use it in the same
command. `service set port` only updates the agent account's own OpenCode configuration.

## 4. Create the scoped AWS deploy profile (elevated, owner account)

Stop using your `personal` admin AWS profile from the agent account. In an elevated owner
PowerShell window in the platform repo root (after the agent profile exists from step 3):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\agent\New-AgentAwsDeployIdentity.ps1
```

What it does:

- Uses `aws --profile personal` (your existing admin profile) to ensure IAM user
  `neatsprint-deploy` exists and attaches the deploy-only inline policy from
  `aws-deploy-policy.json`.
- Creates one access key and writes a single `neatsprint-deploy` profile into
  `C:\Users\aiagent\.aws\credentials` and `config`; the secret is not printed.
- Restricts `.aws` ACLs so only `aiagent`, Administrators and SYSTEM can read them.
- Verifies the scoped credentials with `sts get-caller-identity` and (with `-Rotate`) deletes old
  keys only after verification. If the IAM user already has two keys, delete one manually first.

The policy allows only:

- `s3:ListBucket`, `s3:GetBucketLocation` on `tasks.neatsprint.com` and `blog.neatsprint.com`
- `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` under those two buckets
- `cloudfront:CreateInvalidation`, `GetInvalidation`, `ListInvalidations` on distributions
  `E3C9W44NX38D0N` and `E1K9MCU0WY3GRN`

Your admin `personal` profile remains in your account and is denied to the agent.

In the agent shell verify:

```powershell
aws sts get-caller-identity                         # should be neatsprint-deploy
aws s3 ls s3://blog.neatsprint.com                  # should list objects
aws s3 ls s3://tasks.neatsprint.com                 # should list objects
aws iam list-users                                  # expected: AccessDenied
aws ec2 describe-instances --region ap-south-1      # expected: AccessDenied
```

Plain `aws s3 ls` with no bucket (ListBuckets) is **denied by design**; list the two allowed
buckets explicitly. `aws s3api list-buckets` is also expected to return `AccessDenied`.

When deploying the blog use `.\scripts\deploy.ps1 -Profile neatsprint-deploy`; website deploy
commands use `--profile neatsprint-deploy` (or `aws configure` profile resolution from
`AWS_PROFILE`, which `agent-shell.ps1` sets when the credentials file exists).

## 5. After setup

- Use the agent shell (or `Start-AgentSession.ps1 -OpenCode`) for agent work; keep your owner
  account for account administration, Docker, IAM/EC2/Route53/ACM and GitHub review/merge.
- Recommended: after the agent is isolated, rotate the owner's admin AWS access key and any
  other production/admin secret that may have been readable by the previous session. Never paste
  secrets into chat or commit them.
- To undo the ACL restrictions: run `Undo-AgentIsolation.ps1` from an elevated owner PowerShell.
  Remove the `aiagent` local user and `D:\agent` manually if you want a full rollback.
- `IMP-AIO-03` is complete only after the checks in step 3 and step 4 pass and the owner's admin
  profile is confirmed unreadable from the agent account.
