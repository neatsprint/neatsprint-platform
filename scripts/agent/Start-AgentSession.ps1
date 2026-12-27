#requires -Version 5.1
<#
.SYNOPSIS
Starts a PowerShell session as the isolated NeatSprint agent account.

.DESCRIPTION
Prompts for the agent account password via Windows runas, then opens PowerShell in
C:\agent\neatsprint-platform using the environment prepared by New-AgentAccount.ps1.

.PARAMETER OpenCode
Also start the OpenCode Desktop app copied under C:\agent\tools after the shell opens.
#>
[CmdletBinding()]
param(
    [string]$AgentAccount = "neatsprint-agent",
    [switch]$OpenCode
)

$ErrorActionPreference = "Stop"
$agentShell = "C:\agent\tools\agent-shell.ps1"
if (-not (Test-Path -LiteralPath $agentShell)) {
    throw "Agent shell helper not found at $agentShell. Run .\scripts\agent\New-AgentAccount.ps1 first."
}

$inner = "powershell.exe -NoExit -ExecutionPolicy Bypass -File $agentShell"
if ($OpenCode) {
    $inner += " -OpenCode"
}
$runAsUser = "$env:COMPUTERNAME\$AgentAccount"

Write-Host "Starting an isolated agent session as $runAsUser."
Write-Host "Enter the agent account password in the runas prompt (nothing is saved by this script)."
& "$env:SystemRoot\System32\runas.exe" "/user:$runAsUser" $inner
if ($LASTEXITCODE -ne 0) {
    $warning = "runas exited with code {0}. Fallback: sign out and sign in once as {1}, or run: runas /user:{1} powershell.exe" -f $LASTEXITCODE, $AgentAccount
    Write-Warning $warning
}
