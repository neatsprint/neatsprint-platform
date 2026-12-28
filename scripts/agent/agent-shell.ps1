#requires -Version 5.1
<#
.SYNOPSIS
Shell starting point copied to C:\agent\tools\agent-shell.ps1 for the isolated agent account.
#>
[CmdletBinding()]
param(
    [switch]$OpenCode
)

$ErrorActionPreference = "Continue"
$agentAccount = "aiagent"
$toolsDir = "C:\agent\tools"
$workspace = "C:\agent\neatsprint-platform"

if ($env:USERNAME -ne $agentAccount) {
    Write-Warning "This helper is running as '$env:USERNAME', not '$agentAccount'."
    Write-Warning "Run it through scripts\agent\Start-AgentSession.ps1 so the agent account owns the session."
    return
}

$expectedProfile = Join-Path "C:\Users" $agentAccount
if ($env:USERPROFILE -ine $expectedProfile) {
    Write-Host "Correcting profile variables to $expectedProfile (was $env:USERPROFILE)."
    $env:USERPROFILE = $expectedProfile
    $env:LOCALAPPDATA = Join-Path $expectedProfile "AppData\Local"
    $env:APPDATA = Join-Path $expectedProfile "AppData\Roaming"
}

$env:Path = "$toolsDir\bin;$toolsDir\AWSCLIV2;$toolsDir\ai.opencode.desktop;" + $env:Path
if ((Test-Path -LiteralPath (Join-Path $env:USERPROFILE ".aws\credentials")) -and -not $env:AWS_PROFILE) {
    $env:AWS_PROFILE = "neatsprint-deploy"
}

function Start-AgentOpenCode {
    $exe = Join-Path $toolsDir "ai.opencode.desktop\OpenCode.exe"
    if (-not (Test-Path -LiteralPath $exe)) {
        Write-Warning "OpenCode.exe not found at $exe. Install it for this account or copy it under $toolsDir."
        return
    }
    Start-Process -FilePath $exe -WorkingDirectory $workspace
}

Write-Host ""
Write-Host "Isolated AI agent shell"
Write-Host "  User:      $env:USERNAME"
Write-Host "  Profile:   $env:USERPROFILE"
Write-Host "  Workspace: $workspace"
Write-Host "  Tools:     $toolsDir"
Write-Host "  AWS:       $(if ($env:AWS_PROFILE) { $env:AWS_PROFILE } else { '(not configured yet)' })"
Write-Host ""

Set-Location -LiteralPath $workspace
if (Test-Path -LiteralPath (Join-Path $workspace ".git")) {
    $workspaceOwner = (Get-Acl -LiteralPath $workspace).Owner
    if ($workspaceOwner -notlike "*\$agentAccount") {
        $gitWorkspace = $workspace -replace "\\", "/"
        & git config --global --add safe.directory $gitWorkspace 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Workspace owner is $workspaceOwner; added $gitWorkspace to this account's git safe.directory."
        }
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $workspace ".git"))) {
    Write-Host "Workspace is empty. First-time setup:"
    Write-Host "  git clone https://github.com/neatsprint/neatsprint-platform.git ."
    Write-Host "  Copy-Item .env.example .env    # dev-only values; never put admin/prod secrets here"
    Write-Host "  & '$toolsDir\ai.opencode.desktop\OpenCode.exe'   # sign in with this account's own OpenCode auth"
    Write-Host ""
}

if ($OpenCode) {
    Start-AgentOpenCode
}
