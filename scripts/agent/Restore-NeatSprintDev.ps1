#requires -Version 5.1
<#
.SYNOPSIS
Restores the NeatSprint local development environment after Remove-NeatSprintDev.ps1.

.DESCRIPTION
Run from an elevated PowerShell in D:\my\dev\ns (Run as administrator). It:
  1. reads the newest encrypted local env/key backup (prompts for its password);
  2. clones https://github.com/neatsprint/neatsprint-platform.git into the owner workspace
     D:\my\dev\neatsprint-platform and (unless -SkipAgentWorkspace) the agent workspace
     D:\agent\neatsprint-platform, initializes public and private submodules where credentials allow;
  3. restores the backed-up .env/key files into the workspaces;
  4. sets D:\agent\neatsprint-platform ACL/owner for aiagent and refreshes D:\agent\tools\agent-shell.ps1;
  5. optionally runs scripts\bootstrap.ps1 when -Bootstrap is passed.

Keeps and relies on the existing aiagent account, D:\agent\tools, D:\agent\acl-backups,
owner/agent GitHub, OpenCode and AWS profiles. No cloud resources are modified.
#>
[CmdletBinding()]
param(
    [string]$PersistentDir = "D:\my\dev\ns",
    [string]$BackupDir = "D:\my\dev\ns\backups",
    [string]$BackupFile = "",
    [string]$OwnerWorkspace = "D:\my\dev\neatsprint-platform",
    [string]$AgentWorkspace = "D:\agent\neatsprint-platform",
    [string]$AgentAccount = "aiagent",
    [string]$RepoUrl = "https://github.com/neatsprint/neatsprint-platform.git",
    [switch]$SkipPrivateSubmodules,
    [switch]$SkipAgentWorkspace,
    [switch]$Bootstrap,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$commonPath = Join-Path $PSScriptRoot "NsAgentCommon.ps1"
if (-not (Test-Path -LiteralPath $commonPath)) {
    throw "NsAgentCommon.ps1 not found next to this script ($commonPath)."
}
. $commonPath

if (-not $DryRun -and -not (Test-IsElevated)) {
    throw "Run this script from an elevated PowerShell window (Run as administrator) so it can set agent workspace ownership/ACLs."
}
if (-not (Test-Path -LiteralPath $PersistentDir)) {
    New-Item -ItemType Directory -Path $PersistentDir -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}

# Resolve the backup file up front so a wrong password fails before anything is changed.
if (-not $BackupFile) {
    $latest = Get-ChildItem -LiteralPath $BackupDir -Filter "*.nsenc" -File -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($null -ne $latest) {
        $BackupFile = $latest.FullName
    }
}

$agentUser = Get-LocalUser -Name $AgentAccount -ErrorAction SilentlyContinue
$toolsDir = "D:\agent\tools"
$backupExists = ($BackupFile -and (Test-Path -LiteralPath $BackupFile))

if ($DryRun) {
    Write-Step "[dry-run] Persistent scripts directory: $PersistentDir"
    Write-Step "[dry-run] Owner workspace: $OwnerWorkspace (would clone $RepoUrl if missing)"
    if ($SkipAgentWorkspace) {
        Write-Step "[dry-run] Agent workspace: skipped (-SkipAgentWorkspace)"
    } else {
        Write-Step "[dry-run] Agent workspace: $AgentWorkspace (would clone and set ACL/owner for $AgentAccount)"
    }
    if ($agentUser) {
        Write-Step "[dry-run] Local user '$AgentAccount' exists"
    } else {
        Write-Warning "[dry-run] Local user '$AgentAccount' does not exist"
    }
    Write-Step ("[dry-run] Tools directory ${toolsDir} exists=" + (Test-Path -LiteralPath $toolsDir))
    if ($backupExists) {
        Write-Step "[dry-run] Would decrypt and restore local env/keys from $BackupFile (password prompt at run time)"
    } else {
        Write-Warning "[dry-run] No encrypted backup found under $BackupDir; env/key files would not be restored"
    }
    if ($SkipPrivateSubmodules) {
        Write-Step "[dry-run] Private submodules would be skipped"
    } else {
        Write-Step "[dry-run] Would initialize public and private submodules where credentials allow"
    }
    if ($Bootstrap) {
        Write-Step "[dry-run] Would run scripts\bootstrap.ps1 with pwsh after restore"
    }
    return
}

if (-not $agentUser) {
    throw "Local user '$AgentAccount' does not exist. Restore/create the agent account first (New-AgentAccount.ps1) before restoring."
}
if (-not (Test-Path -LiteralPath $toolsDir)) {
    throw "Agent tools directory '$toolsDir' does not exist. Restore/create it with New-AgentAccount.ps1 before restoring."
}

# Read and decrypt the backup before touching the workspaces.
$backupData = $null
if ($backupExists) {
    $backupPassword = Read-BackupPassword -Prompt "Enter the encryption password for $BackupFile"
    try {
        $backupData = Read-EncryptedBackupFile -Path $BackupFile -Password $backupPassword
    } finally {
        $backupPassword = $null
    }
    Write-Step "Decrypted local env/key backup: $BackupFile"
} else {
    Write-Warning "No encrypted local env/key backup found under $BackupDir; continuing without restoring env/key files."
}

function Invoke-GitChecked {
    param(
        [Parameter(Mandatory = $true)][string]$WorkDir,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $exitCode = 0
    $output = @()
    try {
        $output = & git -C $WorkDir @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    $text = (@($output) | ForEach-Object { "$_" } |
        Where-Object { $_ -and $_.Trim() -ne "System.Management.Automation.RemoteException" }) -join "`n"
    return @{ ExitCode = $exitCode; Text = $text }
}

function Initialize-WorkspaceRepo {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Label
    )
    if (Test-Path -LiteralPath $Path) {
        if (-not (Test-Path -LiteralPath (Join-Path $Path ".git"))) {
            $existing = @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue)
            if ($existing.Count -gt 0) {
                throw "$Label workspace $Path exists and is not a git repository and is not empty."
            }
        }
    } else {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }

    if (-not (Test-Path -LiteralPath (Join-Path $Path ".git"))) {
        $parent = Split-Path -Parent $Path
        $clone = Invoke-GitChecked -WorkDir $parent -Arguments @("clone", $RepoUrl, $Path)
        if ($clone.ExitCode -ne 0) {
            throw "git clone failed for $Label workspace $Path`n$($clone.Text)"
        }
        Write-Step "Cloned $RepoUrl to $Path ($Label)"
    } else {
        Write-Step "Git repository already present in $Path ($Label); leaving existing checkout as is."
    }

    $sync = Invoke-GitChecked -WorkDir $Path -Arguments @("submodule", "sync", "--recursive")
    if ($sync.ExitCode -ne 0) {
        Write-Warning "git submodule sync failed in $Path`n$($sync.Text)"
    }
    $publicUpdate = Invoke-GitChecked -WorkDir $Path -Arguments @("submodule", "update", "--init", "--recursive")
    if ($publicUpdate.ExitCode -ne 0) {
        Write-Warning "Public submodule update failed in $Path`n$($publicUpdate.Text)"
    } else {
        Write-Step "Initialized public submodules in $Path ($Label)"
    }

    if (-not $SkipPrivateSubmodules) {
        $privateUpdate = Invoke-GitChecked -WorkDir $Path -Arguments @(
            "-c", "submodule.services/neatsprint-docs.update=checkout",
            "-c", "submodule.services/neatsprint-website.update=checkout",
            "-c", "submodule.services/neatsprint-blogs.update=checkout",
            "submodule", "update", "--init",
            "services/neatsprint-docs", "services/neatsprint-website", "services/neatsprint-blogs"
        )
        if ($privateUpdate.ExitCode -ne 0) {
            Write-Warning "Private submodule update failed in $Path (existing GitHub credentials may not cover the private repos).`n$($privateUpdate.Text)"
        } else {
            Write-Step "Initialized private submodules in $Path ($Label)"
        }
    }
}

function Restore-WorkspaceSecretFiles {
    param(
        [Parameter(Mandatory = $true)][object]$BackupObject,
        [Parameter(Mandatory = $true)][string]$OwnerRoot,
        [string]$AgentRoot = ""
    )
    if ($null -eq $BackupObject -or $null -eq $BackupObject.files) { return 0 }
    $count = 0
    foreach ($entry in @($BackupObject.files)) {
        if (-not $entry.RelativePath) { continue }
        $destinationRoot = if ($entry.Workspace -eq "agent" -and $AgentRoot) { $AgentRoot } else { $OwnerRoot }
        if (-not $destinationRoot) { continue }
        $target = Join-Path $destinationRoot ($entry.RelativePath -replace "/", "\")
        $targetDir = Split-Path -Parent $target
        if ($targetDir -and -not (Test-Path -LiteralPath $targetDir)) {
            New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
        }
        $bytes = [Convert]::FromBase64String($entry.ContentBase64)
        [IO.File]::WriteAllBytes($target, $bytes)
        Write-Host ("  restored [{0}] {1}" -f $entry.Workspace, $entry.RelativePath)
        $count++
    }
    return $count
}

# 1. Clone repositories and initialize submodules.
Initialize-WorkspaceRepo -Path $OwnerWorkspace -Label "owner"
if (-not $SkipAgentWorkspace) {
    Initialize-WorkspaceRepo -Path $AgentWorkspace -Label "agent"
}

# 2. Restore local env/key files from the encrypted backup.
$restoredCount = 0
if ($null -ne $backupData) {
    $agentRootArg = if ($SkipAgentWorkspace) { "" } else { $AgentWorkspace }
    $restoredCount = Restore-WorkspaceSecretFiles -BackupObject $backupData -OwnerRoot $OwnerWorkspace `
        -AgentRoot $agentRootArg
    Write-Step "Restored $restoredCount local env/key file(s) from backup."
    if (-not $SkipAgentWorkspace) {
        $ownerEnv = Join-Path $OwnerWorkspace ".env"
        $agentEnv = Join-Path $AgentWorkspace ".env"
        if ((Test-Path -LiteralPath $ownerEnv) -and -not (Test-Path -LiteralPath $agentEnv)) {
            Copy-Item -LiteralPath $ownerEnv -Destination $agentEnv -Force
            Write-Step "Copied restored .env into the agent workspace."
        }
    }
}

# 3. Refresh the agent shell helper from the restored repo.
$shellSource = Join-Path $OwnerWorkspace "scripts\agent\agent-shell.ps1"
$shellDest = Join-Path $toolsDir "agent-shell.ps1"
if (Test-Path -LiteralPath $shellSource) {
    Copy-Item -LiteralPath $shellSource -Destination $shellDest -Force
    Write-Step "Refreshed $shellDest from the restored repository."
} else {
    Write-Warning "agent-shell.ps1 not found in $OwnerWorkspace; left $shellDest unchanged."
}

# 4. Give the agent workspace the proper ACLs/ownership.
if (-not $SkipAgentWorkspace) {
    Set-AgentWorkspaceAcl -Path $AgentWorkspace -AgentAccount $AgentAccount
    if (-not (Set-AgentWorkspaceOwner -Path $AgentWorkspace -AgentAccount $AgentAccount)) {
        Write-Warning "Could not set ownership of $AgentWorkspace to $AgentAccount. Run elevated: icacls `"$AgentWorkspace`" /setowner `"$env:COMPUTERNAME\$AgentAccount`" /T /C /Q"
    } else {
        Write-Step "Set $AgentWorkspace ACLs/owner for $AgentAccount."
    }
}

# 5. Optional local stack bootstrap.
if ($Bootstrap) {
    $bootstrapScript = Join-Path $OwnerWorkspace "scripts\bootstrap.ps1"
    if (-not (Test-Path -LiteralPath $bootstrapScript)) {
        Write-Warning "bootstrap.ps1 not found at $bootstrapScript; skipping bootstrap."
    } else {
        $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
        if ($null -eq $pwsh) {
            Write-Warning "Bootstrap requires PowerShell 7 (pwsh), which was not found. Run it manually later: pwsh -File `"$bootstrapScript`""
        } else {
            Write-Step "Running $bootstrapScript ..."
            Push-Location $OwnerWorkspace
            try {
                & $pwsh.Source -NoProfile -File $bootstrapScript
                $bootstrapExit = $LASTEXITCODE
            } finally {
                Pop-Location
            }
            if ($bootstrapExit -ne 0) {
                Write-Warning "bootstrap.ps1 exited with code $bootstrapExit. Check Docker Desktop and rerun if needed."
            } else {
                Write-Step "Bootstrap finished."
            }
        }
    }
}

Write-Host ""
Write-Step "NeatSprint local development environment restored."
Write-Host "  Owner workspace: $OwnerWorkspace"
if (-not $SkipAgentWorkspace) { Write-Host "  Agent workspace: $AgentWorkspace (aiagent)" }
if ($backupExists) { Write-Host "  Env/keys backup: $BackupFile ($restoredCount file(s) restored)" } else { Write-Host "  Env/keys backup: none found (copy .env.example to .env if needed)" }
Write-Host "  Preserved: aiagent account, D:\agent\tools, D:\agent\acl-backups, installed tools, GitHub/OpenCode/AWS profiles."
Write-Host "Next: open the repo in the owner or agent shell; optional stack start: .\scripts\bootstrap.ps1 (from the repo root, with Docker running)."
