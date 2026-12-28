#requires -Version 5.1
<#
.SYNOPSIS
Removes NeatSprint development artifacts from this machine after taking an encrypted backup of
local env/key files.

.DESCRIPTION
Removes the local NeatSprint workspaces, Docker containers/networks/volumes/images belonging to
the `neatsprint` compose project and images named `neatsprint-*`/`ghcr.io/neatsprint/*`.

Keeps: the `aiagent` Windows account/profile, C:\agent\tools, C:\agent\acl-backups, installed
tools, owner/agent GitHub/OpenCode/AWS profiles, the scripts and encrypted backups in
C:\my\dev\ns, and all GitHub/AWS cloud resources.

Run from C:\my\dev\ns (outside the workspaces). Close OpenCode and any terminals inside the
workspaces first. Use -DryRun to preview.
#>
[CmdletBinding()]
param(
    [string[]]$WorkspacePaths = @("C:\my\dev\neatsprint-platform", "C:\agent\neatsprint-platform"),
    [string]$PersistentDir = "C:\my\dev\ns",
    [string]$BackupDir = "C:\my\dev\ns\backups",
    [string]$ComposeProject = "neatsprint",
    [switch]$SkipDocker,
    [switch]$SkipBackup,
    [switch]$DryRun,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$commonPath = Join-Path $PSScriptRoot "NsAgentCommon.ps1"
if (-not (Test-Path -LiteralPath $commonPath)) {
    throw "NsAgentCommon.ps1 not found next to this script ($commonPath)."
}
. $commonPath

$persistentFull = [IO.Path]::GetFullPath($PersistentDir).TrimEnd("\")
$currentDir = [IO.Path]::GetFullPath((Get-Location).Path).TrimEnd("\")

$validatedWorkspaces = @()
foreach ($ws in $WorkspacePaths) {
    if ([string]::IsNullOrWhiteSpace($ws)) { continue }
    $full = [IO.Path]::GetFullPath($ws).TrimEnd("\")
    if ($full.Length -le 3) {
        throw "Refusing to remove a drive root: $full"
    }
    if ($full -ieq $persistentFull -or $persistentFull.StartsWith($full + "\", [StringComparison]::OrdinalIgnoreCase) -or
        $full.StartsWith($persistentFull + "\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing workspace path overlapping the persistent scripts directory: $full"
    }
    if ($full -imatch '^[A-Za-z]:\\agent\\(tools|acl-backups)$') {
        throw "Refusing to remove preserved agent directory: $full"
    }
    if ($currentDir.StartsWith($full + "\", [StringComparison]::OrdinalIgnoreCase) -or $currentDir -ieq $full) {
        throw "Run this script from outside the workspace being removed (currently in $currentDir)."
    }
    $validatedWorkspaces += $full
}

if (-not (Test-Path -LiteralPath $persistentFull)) {
    New-Item -ItemType Directory -Path $persistentFull -Force | Out-Null
}

# Collect local env/key files before anything is deleted.
$secretEntries = @()
foreach ($ws in $validatedWorkspaces) {
    if (Test-Path -LiteralPath $ws) {
        $tag = if ($ws -ieq "C:\agent\neatsprint-platform") { "agent" } else { "owner" }
        $secretEntries += @(Get-WorkspaceSecretEntries -Workspace $ws -Tag $tag)
    }
}

if ($DryRun) {
    Write-Step "[dry-run] Persistent scripts directory: $persistentFull"
    Write-Step "[dry-run] Workspaces to remove:"
    foreach ($ws in $validatedWorkspaces) {
        $exists = Test-Path -LiteralPath $ws
        Write-Host ("  {0} (exists={1})" -f $ws, $exists)
    }
    Write-Step ("[dry-run] Local env/key files that would be backed up ({0}):" -f $secretEntries.Count)
    foreach ($entry in $secretEntries) {
        Write-Host ("  [{0}] {1}" -f $entry.Workspace, $entry.RelativePath)
    }
    if ($secretEntries.Count -gt 0 -and -not $SkipBackup) {
        Write-Step "[dry-run] Would prompt for an encryption password and write an encrypted backup under $BackupDir"
    } elseif ($SkipBackup) {
        Write-Step "[dry-run] -SkipBackup set; env/key files would NOT be backed up"
    }
    if (-not $SkipDocker) {
        Write-Step ("[dry-run] Would remove Docker containers, networks, volumes labelled com.docker.compose.project={0} and images named neatsprint*/ghcr.io/neatsprint/*" -f $ComposeProject)
    }
    Write-Step "[dry-run] Would keep: aiagent account/profile, C:\agent\tools, C:\agent\acl-backups, installed tools, owner/agent GitHub/OpenCode/AWS profiles, $persistentFull and all GitHub/AWS cloud resources."
    return
}

if (-not $Force) {
    Write-Host ""
    Write-Host "This will remove:" -ForegroundColor Yellow
    foreach ($ws in $validatedWorkspaces) { Write-Host "  - $ws (if present)" }
    if (-not $SkipDocker) {
        Write-Host "  - Docker project '$ComposeProject' containers/networks/volumes and neatsprint* images"
    }
    Write-Host "It will keep aiagent, C:\agent\tools, C:\agent\acl-backups, installed tools, GitHub/OpenCode/AWS profiles, $persistentFull and all cloud resources."
    Write-Host ""
    $answer = Read-Host "Type REMOVE to continue"
    if ($answer -cne "REMOVE") {
        Write-Host "Cancelled."
        return
    }
}

# 1. Encrypted backup of local env/key files.
if ($secretEntries.Count -gt 0 -and -not $SkipBackup) {
    if (-not (Test-Path -LiteralPath $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
        Set-OwnerOnlyAcl -Path $BackupDir -Container $true
    }
    $password = Read-NewBackupPassword
    try {
        $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
        $backupFile = Join-Path $BackupDir ("neatsprint-local-secrets-$stamp.nsenc")
        $backupData = [ordered]@{
            createdUtc = (Get-Date).ToUniversalTime().ToString("o")
            machine    = $env:COMPUTERNAME
            files      = @($secretEntries)
        }
        New-EncryptedBackupFile -Path $backupFile -Data $backupData -Password $password
        Set-OwnerOnlyAcl -Path $backupFile -Container $false
        Write-Step "Encrypted backup of $($secretEntries.Count) local env/key file(s) written to $backupFile"
        Write-Host "Remember the backup password; it is required by Restore-NeatSprintDev.ps1." -ForegroundColor Yellow
    } finally {
        $password = $null
    }
} elseif ($secretEntries.Count -eq 0) {
    Write-Step "No local env/key files found to back up."
} else {
    Write-Warning "-SkipBackup set; local env/key files will be removed without a backup."
}

# 2. Docker cleanup (only NeatSprint project resources / images).
if (-not $SkipDocker) {
    $docker = Get-Command docker -ErrorAction SilentlyContinue
    if ($null -eq $docker) {
        Write-Warning "Docker command not found; skipping Docker cleanup."
    } else {
        function Invoke-DockerCapture {
            param([string[]]$Arguments)
            $previous = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            try {
                $output = & docker @Arguments 2>&1
                $exitCode = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $previous
            }
            return @{ ExitCode = $exitCode; Output = @($output | ForEach-Object { "$_" }) }
        }

        $info = Invoke-DockerCapture -Arguments @("info")
        if ($info.ExitCode -ne 0) {
            Write-Warning "Docker daemon is not running; skipping Docker cleanup."
        } else {
            $labelFilter = "label=com.docker.compose.project=$ComposeProject"

            $containerResult = Invoke-DockerCapture -Arguments @("ps", "-aq", "--no-trunc", "--filter", $labelFilter)
            $containerIds = @($containerResult.Output | Where-Object { $_ -match '^[0-9a-fA-F]{12,64}$' })
            foreach ($id in $containerIds) {
                $rm = Invoke-DockerCapture -Arguments @("rm", "-f", $id)
                if ($rm.ExitCode -eq 0) { Write-Step "Removed container $id" } else { Write-Warning "Could not remove container $id" }
            }

            $networkResult = Invoke-DockerCapture -Arguments @("network", "ls", "-q", "--filter", $labelFilter)
            $networkIds = @($networkResult.Output | Where-Object { $_ -and $_.Trim() -and $_ -notmatch 'error|warning' })
            foreach ($net in $networkIds) {
                $rm = Invoke-DockerCapture -Arguments @("network", "rm", $net)
                if ($rm.ExitCode -eq 0) { Write-Step "Removed network $net" } else { Write-Warning "Could not remove network $net" }
            }

            $volumeResult = Invoke-DockerCapture -Arguments @("volume", "ls", "-q", "--filter", $labelFilter)
            $volumeNames = @($volumeResult.Output | Where-Object { $_ -and $_.Trim() -and $_ -notmatch 'error|warning' })
            foreach ($vol in $volumeNames) {
                $rm = Invoke-DockerCapture -Arguments @("volume", "rm", "-f", $vol)
                if ($rm.ExitCode -eq 0) { Write-Step "Removed volume $vol" } else { Write-Warning "Could not remove volume $vol" }
            }

            $imageResult = Invoke-DockerCapture -Arguments @("images", "--format", "{{.Repository}}|{{.ID}}")
            $imageIds = @()
            foreach ($line in $imageResult.Output) {
                if ([string]::IsNullOrWhiteSpace($line) -or $line -notmatch '\|') { continue }
                $repository, $imageId = $line -split '\|', 2
                if ($repository -match '^(?i)(neatsprint($|[-/])|ghcr\.io/neatsprint/)') {
                    $imageIds += $imageId.Trim()
                }
            }
            foreach ($imageId in @($imageIds | Sort-Object -Unique)) {
                $rm = Invoke-DockerCapture -Arguments @("image", "rm", "-f", $imageId)
                if ($rm.ExitCode -eq 0) { Write-Step "Removed image $imageId" } else { Write-Warning "Could not remove image $imageId" }
            }
        }
    }
}

# 3. Remove the local workspaces.
foreach ($ws in $validatedWorkspaces) {
    if (-not (Test-Path -LiteralPath $ws)) {
        Write-Step "Workspace not present: $ws"
        continue
    }
    try {
        Remove-Item -LiteralPath $ws -Recurse -Force -ErrorAction Stop
    } catch {
        & "$env:SystemRoot\System32\cmd.exe" /c "rmdir /s /q `"$ws`"" | Out-Null
    }
    if (Test-Path -LiteralPath $ws) {
        throw "Could not remove workspace $ws. Close OpenCode/terminals using it and retry, or run from an elevated PowerShell."
    }
    Write-Step "Removed workspace $ws"
}

Write-Host ""
Write-Step "NeatSprint local development cleanup complete."
Write-Host "Kept: aiagent account/profile, C:\agent\tools, C:\agent\acl-backups, installed tools, owner/agent GitHub/OpenCode/AWS profiles, $persistentFull, and all GitHub/AWS cloud resources."
Write-Host "Restore later from ${persistentFull}: Restore-NeatSprintDev.ps1 (elevated PowerShell)."
