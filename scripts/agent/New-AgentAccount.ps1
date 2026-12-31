#requires -Version 5.1
<#
.SYNOPSIS
Creates the isolated local standard account and workspace for the AI agent.

.DESCRIPTION
Run from an elevated PowerShell window in the owner's Windows account. Creates the
`aiagent` standard user (prompting for a password), copies the needed local tools
(OpenCode Desktop, AWS CLI, uv) to D:\agent\tools, prepares an isolated workspace at
D:\agent\neatsprint-platform and denies the agent account access to the owner's workspace and
profile. Existing ACLs on denied paths are backed up under D:\agent\acl-backups.

This script does not store passwords, AWS keys or other secrets.

.PARAMETER DryRun
Print the planned actions without making changes.
#>
[CmdletBinding()]
param(
    [string]$AgentAccount = "aiagent",
    [string]$AgentRoot = "D:\agent",
    [string]$Workspace = "D:\agent\neatsprint-platform",
    [string[]]$DenyPaths = @("D:\my\dev", "C:\my\dev", "$env:USERPROFILE"),
    [switch]$SkipToolCopy,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Test-Elevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-FileSystemRule {
    param(
        [Parameter(Mandatory = $true)][Security.Principal.SecurityIdentifier]$Sid,
        [Parameter(Mandatory = $true)][Security.AccessControl.FileSystemRights]$Rights,
        [Parameter(Mandatory = $true)][Security.AccessControl.AccessControlType]$Type
    )
    return New-Object Security.AccessControl.FileSystemAccessRule(
        $Sid,
        $Rights,
        ([Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
            [Security.AccessControl.InheritanceFlags]::ObjectInherit),
        [Security.AccessControl.PropagationFlags]::None,
        $Type
    )
}

function Set-ManagedFolderAcl {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object[]]$Rules
    )
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existing in @($acl.Access)) {
        [void]$acl.RemoveAccessRuleSpecific($existing)
    }
    foreach ($rule in $Rules) {
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Add-AgentDenyAcl {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][Security.Principal.SecurityIdentifier]$AgentSid
    )
    $acl = Get-Acl -LiteralPath $Path
    foreach ($rule in @($acl.Access)) {
        if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Deny) {
            continue
        }
        try {
            $ruleSid = $rule.IdentityReference.Translate(
                [Security.Principal.SecurityIdentifier]
            )
        } catch {
            continue
        }
        if ($ruleSid -eq $AgentSid) {
            Write-Host "Agent deny ACE already present on $Path."
            return
        }
    }
    $denyRule = Get-FileSystemRule -Sid $AgentSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) `
        -Type ([Security.AccessControl.AccessControlType]::Deny)
    $acl.AddAccessRule($denyRule)
    Set-Acl -LiteralPath $Path -AclObject $acl
    Write-Host "Denied ${AgentAccount} access to $Path (inherited to children)."
}

$toolsDir = Join-Path $AgentRoot "tools"
$binDir = Join-Path $toolsDir "bin"
$backupDir = Join-Path $AgentRoot "acl-backups"

if ($DryRun) {
    Write-Host "[dry-run] Would create local standard user '$AgentAccount' (if missing) with a password prompt."
    Write-Host "[dry-run] Would create directories: $AgentRoot, $toolsDir, $Workspace, $backupDir"
    if (-not $SkipToolCopy) {
        Write-Host "[dry-run] Would copy OpenCode Desktop, AWS CLI v2, uv.exe, portable PowerShell 7 (when found) and agent-shell.ps1 into $toolsDir."
    }
    Write-Host "[dry-run] Would apply explicit ACLs: owner/Administrators/SYSTEM FullControl; $AgentAccount read-only on $toolsDir and modify on $Workspace."
    $existing = @($DenyPaths | Where-Object { Test-Path -LiteralPath $_ })
    Write-Host ("[dry-run] Would add inherited Deny FullControl for {0} on: {1}" -f $AgentAccount, ($existing -join ", "))
    exit 0
}

if (-not (Test-Elevated)) {
    throw "Run this script from an elevated PowerShell window (Run as administrator)."
}
if (-not (Get-Command New-LocalUser -ErrorAction SilentlyContinue)) {
    throw "The LocalAccounts module (New-LocalUser) is not available on this Windows installation."
}

$ownerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$adminSid = New-Object Security.Principal.SecurityIdentifier(
    [Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null
)
$systemSid = New-Object Security.Principal.SecurityIdentifier(
    [Security.Principal.WellKnownSidType]::LocalSystemSid, $null
)

# 1. Create the local standard user (no admin group membership is added).
$existingUser = Get-LocalUser -Name $AgentAccount -ErrorAction SilentlyContinue
if ($null -eq $existingUser) {
    $credential = Get-Credential -UserName $AgentAccount `
        -Message "Set a strong password for the new local standard account '$AgentAccount'"
    if ($null -eq $credential) {
        throw "Account creation was cancelled."
    }
    New-LocalUser -Name $AgentAccount -Password $credential.Password `
        -FullName "AI Agent" `
        -Description "Isolated AI agent account" `
        -AccountNeverExpires -PasswordNeverExpires | Out-Null
    Write-Host "Created local standard user '$AgentAccount'."
} else {
    Write-Host "Local user '$AgentAccount' already exists; leaving its password unchanged."
}

$agentSid = (New-Object Security.Principal.NTAccount($AgentAccount)).Translate(
    [Security.Principal.SecurityIdentifier]
)

# 2. Create the isolated directories.
foreach ($dir in @($AgentRoot, $toolsDir, $binDir, $Workspace, $backupDir)) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

# 3. Copy local tools before locking down the tools directory.
if (-not $SkipToolCopy) {
    $opencodeSource = Join-Path $env:LOCALAPPDATA "Programs\ai.opencode.desktop"
    if (Test-Path -LiteralPath $opencodeSource) {
        $opencodeTarget = Join-Path $toolsDir "ai.opencode.desktop"
        if (Test-Path -LiteralPath $opencodeTarget) {
            Remove-Item -LiteralPath $opencodeTarget -Recurse -Force
        }
        Copy-Item -LiteralPath $opencodeSource -Destination $opencodeTarget -Recurse -Force
        Write-Host "Copied OpenCode Desktop into the agent tools directory."
    } else {
        Write-Warning "OpenCode Desktop not found at $opencodeSource; install or copy it under $toolsDir later."
    }

    $awsSource = Join-Path $env:LOCALAPPDATA "Programs\Amazon\AWSCLIV2"
    if (Test-Path -LiteralPath $awsSource) {
        $awsTarget = Join-Path $toolsDir "AWSCLIV2"
        if (Test-Path -LiteralPath $awsTarget) {
            Remove-Item -LiteralPath $awsTarget -Recurse -Force
        }
        Copy-Item -LiteralPath $awsSource -Destination $awsTarget -Recurse -Force
        Write-Host "Copied AWS CLI v2 into the agent tools directory."
    } else {
        Write-Warning "AWS CLI v2 not found at $awsSource; install or copy it under $toolsDir later."
    }

    $uvSource = Join-Path $env:USERPROFILE ".local\bin\uv.exe"
    if (Test-Path -LiteralPath $uvSource) {
        Copy-Item -LiteralPath $uvSource -Destination (Join-Path $binDir "uv.exe") -Force
        Write-Host "Copied uv.exe into the agent tools directory."
    } else {
        Write-Warning "uv.exe not found at $uvSource; install or copy it under $binDir later."
    }

    # Portable PowerShell 7 for the agent shell (falls back to Windows PowerShell 5.1 when absent).
    $pwshTarget = Join-Path $toolsDir "pwsh"
    $pwshSource = $null
    if (Test-Path -LiteralPath "C:\Program Files\PowerShell\7\pwsh.exe") {
        $pwshSource = "C:\Program Files\PowerShell\7"
    } else {
        $pwshPackage = Get-AppxPackage -Name "Microsoft.PowerShell" -ErrorAction SilentlyContinue |
            Sort-Object Version -Descending | Select-Object -First 1
        if ($pwshPackage -and (Test-Path -LiteralPath (Join-Path $pwshPackage.InstallLocation "pwsh.exe"))) {
            $pwshSource = $pwshPackage.InstallLocation
        }
    }
    if ($pwshSource) {
        if (Test-Path -LiteralPath $pwshTarget) {
            Remove-Item -LiteralPath $pwshTarget -Recurse -Force
        }
        Copy-Item -LiteralPath $pwshSource -Destination $pwshTarget -Recurse -Force
        Write-Host "Copied portable PowerShell 7 into the agent tools directory."
    } else {
        Write-Warning "PowerShell 7 not found; the agent shell will use Windows PowerShell 5.1 unless -ShellExe is passed."
    }
}

$agentShellSource = Join-Path $PSScriptRoot "agent-shell.ps1"
if (-not (Test-Path -LiteralPath $agentShellSource)) {
    throw "agent-shell.ps1 not found next to this script ($agentShellSource)."
}
Copy-Item -LiteralPath $agentShellSource -Destination (Join-Path $toolsDir "agent-shell.ps1") -Force

# 4. Apply explicit ACLs to managed directories.
Set-ManagedFolderAcl -Path $AgentRoot -Rules @(
    (Get-FileSystemRule -Sid $ownerSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $adminSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $systemSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $agentSid -Rights ([Security.AccessControl.FileSystemRights]::ReadAndExecute) -Type ([Security.AccessControl.AccessControlType]::Allow))
)
Set-ManagedFolderAcl -Path $toolsDir -Rules @(
    (Get-FileSystemRule -Sid $ownerSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $adminSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $systemSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $agentSid -Rights ([Security.AccessControl.FileSystemRights]::ReadAndExecute) -Type ([Security.AccessControl.AccessControlType]::Allow))
)
Set-ManagedFolderAcl -Path $Workspace -Rules @(
    (Get-FileSystemRule -Sid $ownerSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $adminSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $systemSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $agentSid -Rights ([Security.AccessControl.FileSystemRights]::Modify) -Type ([Security.AccessControl.AccessControlType]::Allow))
)
Set-ManagedFolderAcl -Path $backupDir -Rules @(
    (Get-FileSystemRule -Sid $ownerSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $adminSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow)),
    (Get-FileSystemRule -Sid $systemSid -Rights ([Security.AccessControl.FileSystemRights]::FullControl) -Type ([Security.AccessControl.AccessControlType]::Allow))
)

# Make the agent own the workspace root so git does not reject it as dubious ownership.
$agentOwner = "$env:COMPUTERNAME\$AgentAccount"
& "$env:SystemRoot\System32\icacls.exe" $Workspace /setowner $agentOwner | Out-Null
if ($LASTEXITCODE -ne 0) {
    $gitWorkspace = $Workspace -replace "\\", "/"
    Write-Warning "Could not set workspace owner to ${AgentAccount}. In the agent shell run: git config --global --add safe.directory $gitWorkspace"
} else {
    Write-Host "Set workspace owner to $AgentAccount for git ownership checks."
}

# 5. Back up existing ACLs and deny the agent account access to owner paths.
$backup = @()
foreach ($path in @($DenyPaths | Select-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $path)) {
        Write-Warning "Deny path not found, skipping: $path"
        continue
    }
    $backup += [pscustomobject]@{
        Path = $path
        Sddl = (Get-Acl -LiteralPath $path).Sddl
    }
}
if ($backup.Count -gt 0) {
    $backupFile = Join-Path $backupDir ("acl-backup-{0}.json" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
    $backup | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $backupFile -Encoding UTF8
    Write-Host "Saved ACL backup: $backupFile"
    foreach ($entry in $backup) {
        Add-AgentDenyAcl -Path $entry.Path -AgentSid $agentSid
    }
}

Write-Host ""
Write-Host "Agent account setup complete."
Write-Host "  Agent account: $AgentAccount (standard user)"
Write-Host "  Workspace:     $Workspace (empty; clone inside the agent shell)"
Write-Host "  Tools:         $toolsDir"
Write-Host ""
Write-Host "Next: run .\scripts\agent\Start-AgentSession.ps1 from the platform repository (owner shell),"
Write-Host "then follow scripts\agent\README.md to set up the repo, OpenCode login and the scoped AWS profile."
