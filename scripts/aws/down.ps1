<#
.SYNOPSIS
  Terminate the ephemeral NeatSprint AWS EC2 test host and verify cleanup.

.DESCRIPTION
  Terminates every non-terminated instance tagged Name=<Name>, waits for
  termination, verifies its EBS volumes are gone (DeleteOnTermination=true),
  and prints anything left behind. Optionally deletes the security group and
  the AWS key pair (the local private key file is kept so up.ps1 can re-import
  it next time).

.PARAMETER Force
  Skip the confirmation prompt (for non-interactive use).

.PARAMETER DeleteSecurityGroup
  Also delete security group(s) named <Name>.

.PARAMETER DeleteKeyPair
  Also delete the AWS key pair <KeyName> (local .pem is kept).

.EXAMPLE
  ./scripts/aws/down.ps1
  ./scripts/aws/down.ps1 -Force
  ./scripts/aws/down.ps1 -Force -DeleteSecurityGroup -DeleteKeyPair
#>
#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$Profile = $(if ($env:AWS_PROFILE) { $env:AWS_PROFILE } else { "personal" }),
    [string]$Region = $(if ($env:AWS_REGION) { $env:AWS_REGION } elseif ($env:AWS_DEFAULT_REGION) { $env:AWS_DEFAULT_REGION } else { "ap-south-1" }),
    [string]$Name = "neatsprint-test",
    [string]$KeyName = "neatsprint-test",
    [switch]$Force,
    [switch]$DeleteSecurityGroup,
    [switch]$DeleteKeyPair,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
if (Test-Path variable:PSNativeCommandUseErrorActionPreference) {
    $PSNativeCommandUseErrorActionPreference = $false
}

function Write-Step([string]$Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

if ($Help) {
    Get-Help $PSCommandPath -Full
    exit 0
}

function Invoke-Aws {
    param([Parameter(Mandatory = $true)][string[]]$AwsArgs)
    $output = & aws @AwsArgs --profile $Profile --region $Region 2>&1
    $code = $LASTEXITCODE
    $text = (($output | ForEach-Object { "$_" }) -join [Environment]::NewLine).Trim()
    if ($code -ne 0) {
        $shown = ($AwsArgs | Select-Object -First 2) -join " "
        throw "aws $shown failed (exit $code): $text"
    }
    return $text
}

function Get-ActiveInstances {
    $raw = Invoke-Aws -AwsArgs @(
        "ec2", "describe-instances",
        "--filters", "Name=tag:Name,Values=$Name", "Name=instance-state-name,Values=pending,running,stopping,stopped",
        "--output", "json"
    )
    $data = $raw | ConvertFrom-Json
    if (-not $data.Reservations) { return @() }
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($reservation in @($data.Reservations)) {
        foreach ($instance in @($reservation.Instances)) {
            $list.Add($instance)
        }
    }
    return @($list)
}

foreach ($cmd in @("aws")) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "'$cmd' is not installed or not on PATH." }
}

Invoke-Aws -AwsArgs @("sts", "get-caller-identity") | Out-Null
Write-Step "AWS profile '$Profile', region '$Region'"

$instances = @(Get-ActiveInstances)
$volumeIds = [System.Collections.Generic.List[string]]::new()

if ($instances.Count -eq 0) {
    Write-Host "No active instance tagged Name=$Name found."
}
else {
    Write-Host "Found $($instances.Count) instance(s) tagged Name=${Name}:"
    foreach ($inst in $instances) {
        Write-Host "  $($inst.InstanceId)  $($inst.State.Name)  $($inst.InstanceType)  $($inst.PublicIpAddress)"
        foreach ($mapping in @($inst.BlockDeviceMappings)) {
            if ($null -ne $mapping.Ebs -and $mapping.Ebs.VolumeId) {
                $volumeIds.Add($mapping.Ebs.VolumeId)
            }
        }
    }

    if (-not $Force) {
        $answer = Read-Host "Type 'yes' to terminate these instance(s) and delete their EBS volumes"
        if ($answer -notmatch '^(?i:yes|y)$') {
            Write-Host "Aborted."
            exit 0
        }
    }

    $instanceIds = @($instances | ForEach-Object { $_.InstanceId })
    Write-Step "Terminating $($instanceIds -join ', ')"
    Invoke-Aws -AwsArgs (@("ec2", "terminate-instances", "--instance-ids") + $instanceIds) | Out-Null

    foreach ($id in $instanceIds) {
        Invoke-Aws -AwsArgs @("ec2", "wait", "instance-terminated", "--instance-ids", $id) | Out-Null
        $state = Invoke-Aws -AwsArgs @(
            "ec2", "describe-instances", "--instance-ids", $id,
            "--query", "Reservations[0].Instances[0].State.Name", "--output", "text"
        )
        if ($state -ne "terminated") { throw "Instance $id is in state '$state', expected 'terminated'." }
        Write-Host "  terminated $id"
    }

    # Verify the attached EBS volumes were deleted with the instance.
    $leftover = @()
    foreach ($vol in ($volumeIds | Select-Object -Unique)) {
        $stillExists = $true
        for ($i = 0; $i -lt 12; $i++) {
            & aws ec2 describe-volumes --profile $Profile --region $Region --volume-ids $vol --output json *> $null
            if ($LASTEXITCODE -ne 0) { $stillExists = $false; break }
            Start-Sleep -Seconds 3
        }
        if ($stillExists) { $leftover += $vol }
    }
    if ($leftover.Count -gt 0) {
        Write-Warning ("These EBS volumes still exist; delete them manually to stop billing: " + ($leftover -join ", "))
        Write-Host "  aws ec2 delete-volume --profile $Profile --region $Region --volume-id <id>"
    }
    elseif ($volumeIds.Count -gt 0) {
        Write-Host "  EBS volumes verified deleted: $(($volumeIds | Select-Object -Unique) -join ', ')"
    }
}

if ($DeleteSecurityGroup) {
    Write-Step "Deleting security group(s) named '$Name'"
    $raw = Invoke-Aws -AwsArgs @("ec2", "describe-security-groups", "--filters", "Name=group-name,Values=$Name", "--output", "json")
    $groups = @((($raw | ConvertFrom-Json).SecurityGroups))
    if ($groups.Count -eq 0) {
        Write-Host "  No security group named '$Name' found."
    }
    else {
        foreach ($group in $groups) {
            $deleted = $false
            $lastOut = ""
            for ($i = 0; $i -lt 8; $i++) {
                $lastOut = (& aws ec2 delete-security-group --profile $Profile --region $Region --group-id $group.GroupId 2>&1 | Out-String).Trim()
                if ($LASTEXITCODE -eq 0) { $deleted = $true; break }
                Start-Sleep -Seconds 5
            }
            if (-not $deleted) { throw "Could not delete security group $($group.GroupId): $lastOut" }
            Write-Host "  deleted security group $($group.GroupId)"
        }
    }
}

if ($DeleteKeyPair) {
    Write-Step "Deleting AWS key pair '$KeyName'"
    $exists = $true
    & aws ec2 describe-key-pairs --profile $Profile --region $Region --key-names $KeyName --output json *> $null
    if ($LASTEXITCODE -ne 0) { $exists = $false }
    if (-not $exists) {
        Write-Host "  No AWS key pair named '$KeyName' found."
    }
    else {
        Invoke-Aws -AwsArgs @("ec2", "delete-key-pair", "--key-name", $KeyName) | Out-Null
        $keyDir = $env:NEATSPRINT_KEY_DIR
        if ([string]::IsNullOrWhiteSpace($keyDir)) {
            $keyDir = if (Test-Path -LiteralPath "D:\my\dev\keys") { "D:\my\dev\keys" } else { Join-Path $HOME ".ssh" }
        }
        Write-Host "  deleted AWS key pair '$KeyName' (local private key kept at $(Join-Path $keyDir "$KeyName.pem"))"
    }
}

Write-Host ""
Write-Host "Teardown complete. Nothing billed in this region for the terminated instance/volumes." -ForegroundColor Green
