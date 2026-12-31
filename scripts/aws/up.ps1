<#
.SYNOPSIS
  Create, start and provision the ephemeral NeatSprint AWS EC2 test host.

.DESCRIPTION
  - Reuses an existing non-terminated instance tagged Name=<Name>:
    starts it if stopped, refreshes the SSH security-group rule for your
    current public IP, then runs the full stack setup over SSH.
  - Otherwise creates the default VPC/subnet (if needed), latest Ubuntu 24.04
    ARM64 AMI, key pair, SSH-only security group, and a 30 GB gp3 t4g.small
    instance, then provisions the stack.
  - Idempotent: the remote setup can be re-run on an existing instance.

.PARAMETER Profile
  AWS CLI profile (default: AWS_PROFILE env var, else "personal").

.PARAMETER Region
  AWS region (default: AWS_REGION env var, else "ap-south-1").

.PARAMETER Ref
  Git branch, tag or commit of neatsprint-platform to deploy (default: main).

.PARAMETER SkipSetup
  Only ensure the host exists and is running; do not install/provision the stack.

.EXAMPLE
  ./scripts/aws/up.ps1
  ./scripts/aws/up.ps1 -InstanceType t4g.medium -Ref main
#>
#requires -Version 7.0
[CmdletBinding()]
param(
    [string]$Profile = $(if ($env:AWS_PROFILE) { $env:AWS_PROFILE } else { "personal" }),
    [string]$Region = $(if ($env:AWS_REGION) { $env:AWS_REGION } elseif ($env:AWS_DEFAULT_REGION) { $env:AWS_DEFAULT_REGION } else { "ap-south-1" }),
    [string]$Name = "neatsprint-test",
    [string]$KeyName = "neatsprint-test",
    [string]$InstanceType = "t4g.small",
    [int]$VolumeSize = 30,
    [string]$Ref = "main",
    [switch]$SkipSetup,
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

function Get-KeyPath([string]$Name) {
    if (-not [string]::IsNullOrWhiteSpace($env:NEATSPRINT_KEY_DIR)) {
        return (Join-Path $env:NEATSPRINT_KEY_DIR "$Name.pem")
    }
    $keyDir = if (Test-Path -LiteralPath "D:\my\dev\keys") { "D:\my\dev\keys" } else { Join-Path $HOME ".ssh" }
    return (Join-Path $keyDir "$Name.pem")
}

function Test-LocalKey([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    & ssh-keygen -y -f $Path *> $null
    return ($LASTEXITCODE -eq 0)
}

function Test-AwsKeyPair([string]$KeyName) {
    & aws ec2 describe-key-pairs --profile $Profile --region $Region --key-names $KeyName --output json *> $null
    return ($LASTEXITCODE -eq 0)
}

function Get-MyIp {
    $ip = (Invoke-RestMethod -Uri "https://checkip.amazonaws.com" -TimeoutSec 15).Trim()
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
        throw "Could not determine your public IP address (got '$ip')."
    }
    return $ip
}

function Ensure-KeyPair([string]$KeyName, [string]$KeyPath) {
    $awsHasKey = Test-AwsKeyPair $KeyName
    $localValid = Test-LocalKey $KeyPath

    if ($awsHasKey -and $localValid) {
        Write-Step "Reusing AWS key pair '$KeyName' ($KeyPath)"
        return
    }
    if ($awsHasKey -and -not $localValid) {
        throw ("AWS key pair '$KeyName' already exists, but local private key '$KeyPath' is missing or invalid. " +
            "Restore the matching private key, or rerun with a new -KeyName (e.g. neatsprint-test-2).")
    }

    $dir = Split-Path -Parent $KeyPath
    New-Item -ItemType Directory -Force -Path $dir | Out-Null

    if ($localValid) {
        Write-Step "Importing existing local key $KeyPath as AWS key pair '$KeyName'"
        $pub = (& ssh-keygen -y -f $KeyPath 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or -not $pub) { throw "ssh-keygen could not read $KeyPath" }
        $pubFile = [System.IO.Path]::GetTempFileName()
        try {
            [System.IO.File]::WriteAllText($pubFile, $pub + "`n", [System.Text.Encoding]::ASCII)
            $uri = "fileb://" + ($pubFile -replace '\\', '/')
            Invoke-Aws -AwsArgs @("ec2", "import-key-pair", "--key-name", $KeyName, "--public-key-material", $uri) | Out-Null
        }
        finally {
            Remove-Item -LiteralPath $pubFile -Force -ErrorAction SilentlyContinue
        }
        return
    }

    Write-Step "Creating AWS key pair '$KeyName' -> $KeyPath"
    $raw = Invoke-Aws -AwsArgs @("ec2", "create-key-pair", "--key-name", $KeyName, "--query", "KeyMaterial", "--output", "json")
    $pem = $raw | ConvertFrom-Json
    $pem = (($pem -replace "`r`n", "`n").Trim()) + "`n"

    if (Test-Path -LiteralPath $KeyPath) {
        if ($IsWindows) {
            & icacls $KeyPath /inheritance:r /grant:r "${env:USERNAME}:(F)" *> $null
            (Get-Item -LiteralPath $KeyPath).IsReadOnly = $false
        }
    }
    [System.IO.File]::WriteAllText($KeyPath, $pem, [System.Text.Encoding]::ASCII)
    if ($IsWindows) {
        & icacls $KeyPath /inheritance:r /grant:r "${env:USERNAME}:(F)" *> $null
    }
    if (-not (Test-LocalKey $KeyPath)) {
        throw "Saved private key failed validation: $KeyPath"
    }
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
    return @($list | Sort-Object -Property @{ Expression = { [datetime]$_.LaunchTime } } -Descending)
}

function Get-Instance([string]$InstanceId) {
    $raw = Invoke-Aws -AwsArgs @("ec2", "describe-instances", "--instance-ids", $InstanceId, "--output", "json")
    $data = $raw | ConvertFrom-Json
    return $data.Reservations[0].Instances[0]
}

function Get-PublicIp([string]$InstanceId) {
    for ($i = 0; $i -lt 30; $i++) {
        $ip = Invoke-Aws -AwsArgs @(
            "ec2", "describe-instances", "--instance-ids", $InstanceId,
            "--query", "Reservations[0].Instances[0].PublicIpAddress", "--output", "text"
        )
        if ($ip -and $ip -ne "None") { return $ip }
        Start-Sleep -Seconds 2
    }
    throw "Instance $InstanceId has no public IP address."
}

function Get-DefaultVpc {
    $vpcId = Invoke-Aws -AwsArgs @(
        "ec2", "describe-vpcs", "--filters", "Name=isDefault,Values=true",
        "--query", "Vpcs[0].VpcId", "--output", "text"
    )
    if (-not $vpcId -or $vpcId -eq "None") {
        Write-Step "Creating the default VPC"
        Invoke-Aws -AwsArgs @("ec2", "create-default-vpc", "--output", "json") | Out-Null
        for ($i = 0; $i -lt 15; $i++) {
            $vpcId = Invoke-Aws -AwsArgs @(
                "ec2", "describe-vpcs", "--filters", "Name=isDefault,Values=true",
                "--query", "Vpcs[0].VpcId", "--output", "text"
            )
            if ($vpcId -and $vpcId -ne "None") { break }
            Start-Sleep -Seconds 2
        }
    }
    if (-not $vpcId -or $vpcId -eq "None") { throw "No default VPC is available." }
    return $vpcId
}

function Get-DefaultSubnet([string]$VpcId) {
    for ($i = 0; $i -lt 15; $i++) {
        $subnetId = Invoke-Aws -AwsArgs @(
            "ec2", "describe-subnets",
            "--filters", "Name=vpc-id,Values=$VpcId", "Name=default-for-az,Values=true",
            "--query", "Subnets[0].SubnetId", "--output", "text"
        )
        if ($subnetId -and $subnetId -ne "None") { return $subnetId }
        Start-Sleep -Seconds 2
    }
    throw "No default subnet found in VPC $VpcId."
}

function Get-UbuntuArm64Ami {
    $amiId = Invoke-Aws -AwsArgs @(
        "ec2", "describe-images",
        "--owners", "099720109477",
        "--filters",
        "Name=name,Values=ubuntu/images/hvm-ssd*/ubuntu-noble-24.04-arm64-server-*",
        "Name=state,Values=available",
        "--query", "sort_by(Images,&CreationDate)[-1].ImageId",
        "--output", "text"
    )
    if (-not $amiId -or $amiId -eq "None") { throw "Could not find an Ubuntu 24.04 ARM64 AMI." }
    return $amiId
}

function Get-SecurityGroupId([string]$VpcId) {
    $raw = & aws ec2 describe-security-groups --profile $Profile --region $Region `
        --filters "Name=group-name,Values=$Name" "Name=vpc-id,Values=$VpcId" --output json 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    $data = (($raw | Out-String).Trim()) | ConvertFrom-Json
    if (-not $data.SecurityGroups) { return $null }
    return @($data.SecurityGroups)[0].GroupId
}

function Ensure-SecurityGroup([string]$VpcId) {
    $sgId = Get-SecurityGroupId $VpcId
    if ($sgId) {
        Write-Step "Reusing security group '$Name' ($sgId)"
        return $sgId
    }
    Write-Step "Creating security group '$Name' (SSH only)"
    return (Invoke-Aws -AwsArgs @(
        "ec2", "create-security-group",
        "--group-name", $Name,
        "--description", "NeatSprint test host (SSH only)",
        "--vpc-id", $VpcId,
        "--query", "GroupId", "--output", "text"
    ))
}

function Update-SshRule([string]$SgId, [string]$MyIp) {
    $cidr = "$MyIp/32"
    $raw = Invoke-Aws -AwsArgs @("ec2", "describe-security-groups", "--group-ids", $SgId, "--output", "json")
    $sg = ($raw | ConvertFrom-Json).SecurityGroups[0]
    $existing = @()
    foreach ($perm in @($sg.IpPermissions)) {
        if ($null -eq $perm) { continue }
        if ($perm.IpProtocol -ne "tcp" -or $perm.FromPort -ne 22 -or $perm.ToPort -ne 22) { continue }
        foreach ($range in @($perm.IpRanges)) {
            if ($null -eq $range -or -not $range.CidrIp) { continue }
            $existing += $range.CidrIp
            if ($range.CidrIp -ne $cidr) {
                Invoke-Aws -AwsArgs @(
                    "ec2", "revoke-security-group-ingress", "--group-id", $SgId,
                    "--protocol", "tcp", "--port", "22", "--cidr", $range.CidrIp
                ) | Out-Null
            }
        }
        foreach ($range in @($perm.Ipv6Ranges)) {
            if ($null -eq $range -or -not $range.CidrIpv6) { continue }
            $permJson = ConvertTo-Json -InputObject @(
                @{ IpProtocol = "tcp"; FromPort = 22; ToPort = 22; Ipv6Ranges = @(@{ CidrIpv6 = $range.CidrIpv6 }) }
            ) -Compress -Depth 6
            Invoke-Aws -AwsArgs @(
                "ec2", "revoke-security-group-ingress", "--group-id", $SgId,
                "--ip-permissions", $permJson
            ) | Out-Null
        }
    }
    if ($existing -notcontains $cidr) {
        $out = & aws ec2 authorize-security-group-ingress --profile $Profile --region $Region `
            --group-id $SgId --protocol tcp --port 22 --cidr $cidr 2>&1
        $code = $LASTEXITCODE
        if ($code -ne 0 -and (($out | Out-String) -notmatch 'InvalidPermission\.Duplicate')) {
            throw "Could not authorize SSH from $cidr on $SgId (exit $code): $(($out | Out-String).Trim())"
        }
    }
}

function Wait-ForSsh([string]$Ip, [string]$KeyPath) {
    & ssh-keygen -R $Ip *> $null
    for ($i = 0; $i -lt 40; $i++) {
        & ssh -n -T -i $KeyPath -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=5 `
            -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR "ubuntu@$Ip" "true" *> $null
        if ($LASTEXITCODE -eq 0) { return }
        Start-Sleep -Seconds 6
    }
    throw "SSH did not become reachable on $Ip (key $KeyPath)."
}

function Invoke-RemoteSetup([string]$Ip, [string]$KeyPath, [string]$Ref) {
    if ($Ref -notmatch '^[A-Za-z0-9._/-]+$') { throw "Invalid -Ref value '$Ref'." }
    $remote = Join-Path $PSScriptRoot "remote-setup.sh"
    if (-not (Test-Path -LiteralPath $remote)) { throw "Missing $remote" }
    $content = [System.IO.File]::ReadAllText($remote, [System.Text.Encoding]::UTF8)
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($content))
    $remoteCmd = "echo $b64 | base64 -d > /tmp/neatsprint-remote-setup.sh && bash /tmp/neatsprint-remote-setup.sh --ref $Ref"
    Write-Step "Provisioning the NeatSprint stack on $Ip (first build takes several minutes)"
    & ssh -n -T -i $KeyPath -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new `
        -o ServerAliveInterval=30 -o ServerAliveCountMax=10 "ubuntu@$Ip" $remoteCmd
    if ($LASTEXITCODE -ne 0) { throw "Remote stack setup failed (exit $LASTEXITCODE)." }
}

foreach ($cmd in @("aws", "ssh", "ssh-keygen")) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "'$cmd' is not installed or not on PATH." }
}

$KeyPath = Get-KeyPath $KeyName
Invoke-Aws -AwsArgs @("sts", "get-caller-identity") | Out-Null
Write-Step "AWS profile '$Profile', region '$Region'"

$instances = @(Get-ActiveInstances)
if ($instances.Count -gt 0) {
    $instance = $instances[0]
    if ($instances.Count -gt 1) {
        Write-Warning "Found $($instances.Count) active '$Name' instances; using newest $($instance.InstanceId)."
    }
    $KeyName = $instance.KeyName
    $KeyPath = Get-KeyPath $KeyName
    $state = $instance.State.Name
    Write-Step "Found existing instance $($instance.InstanceId) ($state)"

    if ($state -eq "stopping") {
        Write-Step "Waiting for $($instance.InstanceId) to finish stopping"
        Invoke-Aws -AwsArgs @("ec2", "wait", "instance-stopped", "--instance-ids", $instance.InstanceId) | Out-Null
    }
    if ($state -eq "stopped" -or $state -eq "stopping") {
        Write-Step "Starting instance $($instance.InstanceId)"
        Invoke-Aws -AwsArgs @("ec2", "start-instances", "--instance-ids", $instance.InstanceId) | Out-Null
    }
    if ($state -ne "running") {
        Invoke-Aws -AwsArgs @("ec2", "wait", "instance-running", "--instance-ids", $instance.InstanceId) | Out-Null
    }
    $instance = Get-Instance $instance.InstanceId
    $PublicIp = Get-PublicIp $instance.InstanceId
    $SgId = @($instance.SecurityGroups)[0].GroupId
    $MyIp = Get-MyIp
    Update-SshRule -SgId $SgId -MyIp $MyIp
    Write-Step "SSH ingress on $SgId restricted to $MyIp/32"
}
else {
    Write-Step "No active '$Name' instance; provisioning a new host"
    $MyIp = Get-MyIp
    $VpcId = Get-DefaultVpc
    $SubnetId = Get-DefaultSubnet -VpcId $VpcId
    $AmiId = Get-UbuntuArm64Ami
    Ensure-KeyPair -KeyName $KeyName -KeyPath $KeyPath
    $SgId = Ensure-SecurityGroup -VpcId $VpcId
    Update-SshRule -SgId $SgId -MyIp $MyIp

    Write-Step "Launching $InstanceType ($AmiId) in $Region, SSH from $MyIp/32"
    $InstanceId = Invoke-Aws -AwsArgs @(
        "ec2", "run-instances",
        "--image-id", $AmiId,
        "--instance-type", $InstanceType,
        "--key-name", $KeyName,
        "--security-group-ids", $SgId,
        "--subnet-id", $SubnetId,
        "--associate-public-ip-address",
        "--metadata-options", "HttpEndpoint=enabled,HttpTokens=required",
        "--block-device-mappings", "[{`"DeviceName`":`"/dev/sda1`",`"Ebs`":{`"VolumeSize`":$VolumeSize,`"VolumeType`":`"gp3`",`"DeleteOnTermination`":true}}]",
        "--tag-specifications",
        "ResourceType=instance,Tags=[{Key=Name,Value=$Name}]",
        "ResourceType=volume,Tags=[{Key=Name,Value=$Name}]",
        "--query", "Instances[0].InstanceId", "--output", "text"
    )
    Invoke-Aws -AwsArgs @("ec2", "wait", "instance-running", "--instance-ids", $InstanceId) | Out-Null
    $PublicIp = Get-PublicIp $InstanceId
    $instance = Get-Instance $InstanceId
}

if ($SkipSetup) {
    Write-Host "Skipping stack setup (-SkipSetup)." -ForegroundColor Yellow
}
else {
    if (-not (Test-LocalKey $KeyPath)) {
        throw ("Private key '$KeyPath' is missing or invalid for AWS key pair '$KeyName'. " +
            "Restore the matching key or use a new -KeyName.")
    }
    Wait-ForSsh -Ip $PublicIp -KeyPath $KeyPath
    Invoke-RemoteSetup -Ip $PublicIp -KeyPath $KeyPath -Ref $Ref
}

Write-Host ""
Write-Host "NeatSprint test host is ready." -ForegroundColor Green
Write-Host "  Instance : $($instance.InstanceId) ($($instance.State.Name))"
Write-Host "  Public IP: $PublicIp"
Write-Host "  SSH      : ssh -i `"$KeyPath`" ubuntu@$PublicIp"
Write-Host "  Tunnel   :"
Write-Host "    ssh -i `"$KeyPath`" -N -L 3000:127.0.0.1:3000 -L 8000:127.0.0.1:8000 -L 8025:127.0.0.1:8025 -L 8089:127.0.0.1:8089 -L 9001:127.0.0.1:9001 ubuntu@$PublicIp"
Write-Host "  Web      : http://localhost:3000"
Write-Host "  API      : http://localhost:8000/api/v1"
