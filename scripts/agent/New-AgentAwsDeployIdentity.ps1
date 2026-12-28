#requires -Version 5.1
<#
.SYNOPSIS
Creates the scoped website/blog AWS credentials for the isolated agent account.

.DESCRIPTION
Run from an elevated PowerShell window in the owner's Windows account after the agent profile
exists. Uses the owner's admin AWS profile (`personal` by default) to create/update the IAM user
`neatsprint-deploy`, attach the deploy-only inline policy from `aws-deploy-policy.json` and write a
single `neatsprint-deploy` profile into C:\Users\<agent>\.aws with agent-readable ACLs. The access
key secret is never written to the console.

The policy allows only S3 access to `tasks.neatsprint.com` and `blog.neatsprint.com` and
CloudFront invalidations for the two site distributions.

.PARAMETER Rotate
Create a new access key, write and verify it, then delete the previous key(s).
#>
[CmdletBinding()]
param(
    [string]$AgentAccount = "aiagent",
    [string]$ProfileName = "neatsprint-deploy",
    [string]$AdminProfile = "personal",
    [string]$Region = "ap-south-1",
    [string]$IamUser = "neatsprint-deploy",
    [string]$PolicyFile = "",
    [switch]$Rotate
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($PolicyFile)) {
    $scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
    $PolicyFile = Join-Path $scriptDir "aws-deploy-policy.json"
}

function Test-Elevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Aws {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $exitCode = 0
    try {
        $output = & aws @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($exitCode -ne 0) {
        $text = (@($output) | ForEach-Object { "$_" } |
            Where-Object { $_ -and $_.Trim() -ne "System.Management.Automation.RemoteException" }) -join "`n"
        throw ("aws {0} failed (exit {1}): {2}" -f (
            $Arguments -join " "
        ), $exitCode, $text.Trim())
    }
    return $output
}

function Convert-FromAwsJson {
    param([string[]]$Lines)
    return ((($Lines | Out-String).Trim()) | ConvertFrom-Json)
}

function Set-ProfileFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$ExpectedHeader,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $backup = $null
    if (Test-Path -LiteralPath $Path) {
        $existing = Get-Content -LiteralPath $Path -Raw
        $headers = [regex]::Matches($existing, "(?m)^\s*\[([^\]]+)\]\s*$") |
            ForEach-Object { $_.Groups[1].Value.Trim() }
        $other = @($headers | Where-Object { $_ -ne $ExpectedHeader })
        if ($other.Count -gt 0) {
            throw "Refusing to overwrite $Path because it contains other profiles: $($other -join ', '). Merge manually."
        }
        $backup = "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item -LiteralPath $Path -Destination $backup -Force
    }
    Set-Content -LiteralPath $Path -Value $Content -Encoding ASCII -NoNewline
    return $backup
}

function Test-ScopedAwsProfile {
    param(
        [Parameter(Mandatory = $true)][string]$CredPath,
        [Parameter(Mandatory = $true)][string]$ConfigPath,
        [Parameter(Mandatory = $true)][string]$Profile,
        [Parameter(Mandatory = $true)][string]$ExpectedAccount,
        [int]$Attempts = 8
    )
    $previousShared = $env:AWS_SHARED_CREDENTIALS_FILE
    $previousConfig = $env:AWS_CONFIG_FILE
    $previousProfile = $env:AWS_PROFILE
    $lastError = "no verification attempt ran"
    try {
        $env:AWS_SHARED_CREDENTIALS_FILE = $CredPath
        $env:AWS_CONFIG_FILE = $ConfigPath
        $env:AWS_PROFILE = $Profile
        for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
            $previousErrorAction = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $exitCode = 0
            $output = @()
            try {
                $output = & aws sts get-caller-identity --profile $Profile --output json 2>&1
                $exitCode = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $previousErrorAction
            }
            $text = (@($output) | ForEach-Object { "$_" } |
                Where-Object { $_ -and $_.Trim() -ne "System.Management.Automation.RemoteException" }) -join "`n"
            if ($exitCode -eq 0) {
                try {
                    $identity = ($text.Trim()) | ConvertFrom-Json
                    if ($identity.Account -eq $ExpectedAccount) {
                        return @{ Ok = $true; Error = "" }
                    }
                    $lastError = "scoped identity resolved to account '$($identity.Account)', expected '$ExpectedAccount'"
                } catch {
                    $lastError = "could not parse STS response: $text"
                }
            } else {
                $lastError = "exit $exitCode`: $($text.Trim())"
            }
            if ($attempt -lt $Attempts) {
                Start-Sleep -Seconds 2
            }
        }
    } finally {
        $env:AWS_SHARED_CREDENTIALS_FILE = $previousShared
        $env:AWS_CONFIG_FILE = $previousConfig
        $env:AWS_PROFILE = $previousProfile
    }
    return @{ Ok = $false; Error = $lastError }
}

function Set-AgentAwsAcl {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][bool]$Container
    )
    $ownerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $adminSid = New-Object Security.Principal.SecurityIdentifier(
        [Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null
    )
    $systemSid = New-Object Security.Principal.SecurityIdentifier(
        [Security.Principal.WellKnownSidType]::LocalSystemSid, $null
    )
    $agentSid = (New-Object Security.Principal.NTAccount($AgentAccount)).Translate(
        [Security.Principal.SecurityIdentifier]
    )
    $flags = [Security.AccessControl.InheritanceFlags]::None
    $agentRights = [Security.AccessControl.FileSystemRights]::Read
    if ($Container) {
        $flags = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
            [Security.AccessControl.InheritanceFlags]::ObjectInherit
        $agentRights = [Security.AccessControl.FileSystemRights]::ReadAndExecute
    }
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existing in @($acl.Access)) {
        [void]$acl.RemoveAccessRuleSpecific($existing)
    }
    foreach ($pair in @(
        @($ownerSid, [Security.AccessControl.FileSystemRights]::FullControl),
        @($adminSid, [Security.AccessControl.FileSystemRights]::FullControl),
        @($systemSid, [Security.AccessControl.FileSystemRights]::FullControl),
        @($agentSid, $agentRights)
    )) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule(
            $pair[0], $pair[1], $flags,
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

if (-not (Test-Elevated)) {
    throw "Run this script from an elevated PowerShell window (Run as administrator)."
}
if (-not (Get-Command aws -ErrorAction SilentlyContinue)) {
    throw "AWS CLI ('aws') not found in PATH; run from the owner's PowerShell."
}
if (-not (Test-Path -LiteralPath $PolicyFile)) {
    throw "Policy file not found: $PolicyFile"
}
# Validate policy JSON before sending it to IAM.
[void](Get-Content -LiteralPath $PolicyFile -Raw | ConvertFrom-Json)

$agentProfileDir = Join-Path "C:\Users" $AgentAccount
if (-not (Test-Path -LiteralPath $agentProfileDir)) {
    throw "Agent profile '$agentProfileDir' does not exist yet. Launch the agent shell once (Start-AgentSession.ps1), then rerun this script."
}

$awsDir = Join-Path $agentProfileDir ".aws"
$credPath = Join-Path $awsDir "credentials"
$configPath = Join-Path $awsDir "config"

$adminIdentity = Convert-FromAwsJson (Invoke-Aws -Arguments @(
    "sts", "get-caller-identity", "--profile", $AdminProfile, "--output", "json"
))
Write-Host "Using admin AWS profile '$AdminProfile' in account $($adminIdentity.Account)."

$userExists = $true
try {
    Invoke-Aws -Arguments @("iam", "get-user", "--user-name", $IamUser, "--profile", $AdminProfile) | Out-Null
} catch {
    if ($_.Exception.Message -notmatch "NoSuchEntity|not found") {
        throw
    }
    $userExists = $false
}
if (-not $userExists) {
    Invoke-Aws -Arguments @("iam", "create-user", "--user-name", $IamUser, "--profile", $AdminProfile) | Out-Null
    Write-Host "Created IAM user '$IamUser'."
}

$policyUri = "file://" + ((Resolve-Path -LiteralPath $PolicyFile).Path -replace "\\", "/")
Invoke-Aws -Arguments @(
    "iam", "put-user-policy",
    "--user-name", $IamUser,
    "--policy-name", "NeatsprintWebsiteBlogDeploy",
    "--policy-document", $policyUri,
    "--profile", $AdminProfile
) | Out-Null
Write-Host "Attached/updated inline policy 'NeatsprintWebsiteBlogDeploy' on '$IamUser'."

$profileFlag = "(?m)^\s*\[" + [regex]::Escape($ProfileName) + "\]\s*$"
$hasProfile = (Test-Path -LiteralPath $credPath) -and
    ((Get-Content -LiteralPath $credPath -Raw) -match $profileFlag)
$replacingProfile = $false

if ($hasProfile -and -not $Rotate) {
    $existingCheck = Test-ScopedAwsProfile -CredPath $credPath -ConfigPath $configPath `
        -Profile $ProfileName -ExpectedAccount $adminIdentity.Account -Attempts 2
    if ($existingCheck.Ok) {
        Write-Host "Profile '$ProfileName' already exists and verified at $credPath; policy updated."
        exit 0
    }
    Write-Warning "Existing profile '$ProfileName' failed verification ($($existingCheck.Error)); issuing a new key."
    $replacingProfile = $true
}

$keyLines = Invoke-Aws -Arguments @(
    "iam", "list-access-keys", "--user-name", $IamUser,
    "--profile", $AdminProfile, "--query", "AccessKeyMetadata[].AccessKeyId", "--output", "json"
)
$existingKeys = @(
    (Convert-FromAwsJson $keyLines) | Where-Object { $_ -and $_.ToString().Trim() }
)
if ($existingKeys.Count -ge 2) {
    throw "IAM user '$IamUser' already has 2 access keys. Delete an old key in IAM before running this script."
}

Write-Host "Creating access key for IAM user '$IamUser' (secret not displayed)."
$keyJson = Convert-FromAwsJson (Invoke-Aws -Arguments @(
    "iam", "create-access-key", "--user-name", $IamUser, "--profile", $AdminProfile, "--output", "json"
))
$newKeyId = $keyJson.AccessKey.AccessKeyId
$newSecret = $keyJson.AccessKey.SecretAccessKey

if (-not (Test-Path -LiteralPath $awsDir)) {
    New-Item -ItemType Directory -Path $awsDir | Out-Null
}
$credentialContent = "[{0}]`r`naws_access_key_id = {1}`r`naws_secret_access_key = {2}`r`n" -f `
    $ProfileName, $newKeyId, $newSecret
$configContent = "[profile {0}]`r`nregion = {1}`r`noutput = json`r`n" -f $ProfileName, $Region
$credBackup = Set-ProfileFile -Path $credPath -ExpectedHeader $ProfileName -Content $credentialContent
$configBackup = Set-ProfileFile -Path $configPath -ExpectedHeader "profile $ProfileName" -Content $configContent
Set-AgentAwsAcl -Path $awsDir -Container $true
Get-ChildItem -LiteralPath $awsDir -Force | ForEach-Object {
    Set-AgentAwsAcl -Path $_.FullName -Container $_.PSIsContainer
}

# Verify the new key; IAM access keys can take a few seconds to become active.
$verify = Test-ScopedAwsProfile -CredPath $credPath -ConfigPath $configPath `
    -Profile $ProfileName -ExpectedAccount $adminIdentity.Account

if (-not $verify.Ok) {
    try {
        Invoke-Aws -Arguments @(
            "iam", "delete-access-key", "--user-name", $IamUser,
            "--access-key-id", $newKeyId, "--profile", $AdminProfile
        ) | Out-Null
    } catch {
        Write-Warning "Could not clean up the new access key $newKeyId after verification failure."
    }
    if ($credBackup -and (Test-Path -LiteralPath $credBackup)) {
        Copy-Item -LiteralPath $credBackup -Destination $credPath -Force
        Remove-Item -LiteralPath $credBackup -Force
    } elseif (Test-Path -LiteralPath $credPath) {
        Remove-Item -LiteralPath $credPath -Force
    }
    if ($configBackup -and (Test-Path -LiteralPath $configBackup)) {
        Copy-Item -LiteralPath $configBackup -Destination $configPath -Force
        Remove-Item -LiteralPath $configBackup -Force
    } elseif (Test-Path -LiteralPath $configPath) {
        Remove-Item -LiteralPath $configPath -Force
    }
    Get-ChildItem -LiteralPath $awsDir -Force -ErrorAction SilentlyContinue | ForEach-Object {
        Set-AgentAwsAcl -Path $_.FullName -Container $_.PSIsContainer
    }
    throw "Scoped credential verification failed (new key removed): $($verify.Error)"
}

if ($credBackup -and (Test-Path -LiteralPath $credBackup)) {
    Remove-Item -LiteralPath $credBackup -Force
}
if ($configBackup -and (Test-Path -LiteralPath $configBackup)) {
    Remove-Item -LiteralPath $configBackup -Force
}

if ($Rotate -or $replacingProfile) {
    foreach ($oldKey in $existingKeys) {
        if ($oldKey -ne $newKeyId) {
            Invoke-Aws -Arguments @(
                "iam", "delete-access-key", "--user-name", $IamUser,
                "--access-key-id", $oldKey, "--profile", $AdminProfile
            ) | Out-Null
            Write-Host "Deleted previous access key for '$IamUser'."
        }
    }
}

Write-Host ""
Write-Host "Scoped AWS profile '$ProfileName' written to $credPath (secret not displayed)."
Write-Host "In the agent shell verify:"
Write-Host "  aws sts get-caller-identity"
Write-Host "  aws s3 ls s3://blog.neatsprint.com"
Write-Host "  aws s3 ls s3://tasks.neatsprint.com"
Write-Host "  aws iam list-users      # expected: AccessDenied"
Write-Host "  aws ec2 describe-instances --region $Region   # expected: AccessDenied"
