#requires -Version 5.1
<#
.SYNOPSIS
Restores the ACLs backed up by New-AgentAccount.ps1.

.DESCRIPTION
Run from an elevated PowerShell window. Restores the saved SDDL for every path listed in the
newest ACL backup (or -BackupFile). It does not delete the agent account, tools or workspace.
#>
[CmdletBinding()]
param(
    [string]$BackupFile = ""
)

$ErrorActionPreference = "Stop"

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script from an elevated PowerShell window (Run as administrator)."
}

if (-not $BackupFile) {
    $backupDir = "D:\agent\acl-backups"
    if (-not (Test-Path -LiteralPath $backupDir)) {
        throw "No ACL backup directory found at $backupDir."
    }
    $latest = Get-ChildItem -LiteralPath $backupDir -Filter "acl-backup-*.json" |
        Sort-Object Name -Descending |
        Select-Object -First 1
    if ($null -eq $latest) {
        throw "No ACL backup file found under $backupDir."
    }
    $BackupFile = $latest.FullName
}
if (-not (Test-Path -LiteralPath $BackupFile)) {
    throw "Backup file not found: $BackupFile"
}

$entries = @(Get-Content -LiteralPath $BackupFile -Raw | ConvertFrom-Json)
foreach ($entry in $entries) {
    if (-not (Test-Path -LiteralPath $entry.Path)) {
        Write-Warning "Skipping missing path: $($entry.Path)"
        continue
    }
    $acl = Get-Acl -LiteralPath $entry.Path
    $acl.SetSecurityDescriptorSddlForm($entry.Sddl)
    Set-Acl -LiteralPath $entry.Path -AclObject $acl
    Write-Host "Restored ACL on $($entry.Path)."
}

Write-Host "Restored from $BackupFile. The agent account, D:\agent and the workspace were not removed."
