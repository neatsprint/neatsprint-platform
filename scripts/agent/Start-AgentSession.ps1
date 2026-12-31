#requires -Version 5.1
<#
.SYNOPSIS
Starts a PowerShell session as the isolated agent account.

.DESCRIPTION
Prompts for the agent account password via Windows runas, then opens PowerShell in
D:\agent\neatsprint-platform using the environment prepared by New-AgentAccount.ps1.
Uses the portable PowerShell 7 copy under D:\agent\tools\pwsh when present (the agent
account often cannot use the owner's per-user Store PowerShell alias); otherwise falls
back to Windows PowerShell 5.1 (powershell.exe).

.PARAMETER ShellExe
Optional full path to the PowerShell executable to run as the agent account. Use a
path without spaces (for example D:\agent\tools\pwsh\pwsh.exe) so runas parses it.

.PARAMETER OpenCode
Also start the OpenCode Desktop app copied under D:\agent\tools after the shell opens.
#>
[CmdletBinding()]
param(
    [string]$AgentAccount = "aiagent",
    [string]$ShellExe = "",
    [switch]$OpenCode
)

$ErrorActionPreference = "Stop"
$agentShell = "D:\agent\tools\agent-shell.ps1"
if (-not (Test-Path -LiteralPath $agentShell)) {
    throw "Agent shell helper not found at $agentShell. Run .\scripts\agent\New-AgentAccount.ps1 first."
}

$shellCandidates = @($ShellExe, "D:\agent\tools\pwsh\pwsh.exe") | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
$shellPath = $null
foreach ($candidate in $shellCandidates) {
    if (Test-Path -LiteralPath $candidate) { $shellPath = $candidate; break }
}
if (-not $shellPath) {
    if (-not [string]::IsNullOrWhiteSpace($ShellExe)) {
        throw "PowerShell executable not found: $ShellExe"
    }
    $shellPath = "powershell.exe"
}
if ($shellPath -match '\s') {
    Write-Warning "Shell path '$shellPath' contains spaces; runas may misparse it. Prefer a path without spaces (for example D:\agent\tools\pwsh\pwsh.exe)."
}

$inner = "$shellPath -NoExit -ExecutionPolicy Bypass -File $agentShell"
if ($OpenCode) {
    $inner += " -OpenCode"
}
$runAsUser = "$env:COMPUTERNAME\$AgentAccount"

Write-Host "Starting an isolated agent session as $runAsUser ($shellPath)."
Write-Host "Enter the agent account password in the runas prompt (nothing is saved by this script)."
& "$env:SystemRoot\System32\runas.exe" "/user:$runAsUser" $inner
if ($LASTEXITCODE -ne 0) {
    $warning = "runas exited with code {0}. Fallback: sign out and sign in once as {1}, or run: runas /user:{1} `"$shellPath -NoExit -ExecutionPolicy Bypass -File $agentShell`"" -f $LASTEXITCODE, $AgentAccount
    Write-Warning $warning
}
