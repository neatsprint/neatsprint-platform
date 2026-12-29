<#
.SYNOPSIS
Creates (or starts/reuses) an Ubuntu ARM64 EC2 development host for NeatSprint.

.DESCRIPTION
Creates the default VPC/subnet if missing, an SSH-only security group locked to your current
public IP, a reusable SSH key pair, and an Ubuntu 24.04 LTS ARM64 instance (default:
t4g.small, 30 GB gp3) tagged Name=neatsprint-test. If an active instance with that tag
already exists, it starts it (if stopped), updates the SSH rule and prints connection info.
Otherwise it tries a one-time Spot instance first and falls back to On-Demand only if Spot
capacity is unavailable or the Spot request does not start within -SpotWaitSeconds.
Does not provision the stack; run Configure-NeatSprintEc2.ps1 next.

Uses the `personal` AWS profile and `ap-south-1` region by default. Requires AWS CLI, ssh and
ssh-keygen on PATH. Runs on Windows PowerShell 5.1 and PowerShell 7.

.EXAMPLE
  .\Create-NeatSprintEc2.ps1
  .\Create-NeatSprintEc2.ps1 -InstanceType t4g.medium -Name neatsprint-dev
  .\Create-NeatSprintEc2.ps1 -OnDemand
#>
#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Profile = "personal",
    [string]$Region = "ap-south-1",
    [string]$Name = "neatsprint-test",
    [string]$KeyName = "neatsprint-test",
    [string]$KeyPath = "",
    [string]$InstanceType = "t4g.small",
    [int]$VolumeSize = 30,
    [int]$SpotWaitSeconds = 60,
    [switch]$OnDemand,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
if (Test-Path variable:PSNativeCommandUseErrorActionPreference) {
    $PSNativeCommandUseErrorActionPreference = $false
}

function Write-Step([string]$Message) {
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function ConvertTo-NativeJsonArgument([string]$Json) {
    # Windows PowerShell 5.1 strips embedded double quotes from native command arguments unless
    # they are backslash-escaped; PowerShell 7 passes raw JSON correctly.
    if ($PSVersionTable.PSEdition -eq "Core") { return $Json }
    return $Json.Replace('"', '\"')
}

if ($Help) {
    Get-Help $PSCommandPath -Full
    exit 0
}

function Invoke-Aws {
    param([Parameter(Mandatory = $true)][string[]]$AwsArgs)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & aws @AwsArgs --profile $Profile --region $Region 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    $text = (@($output) | ForEach-Object { "$_" } |
        Where-Object { $_ -and $_.Trim() -ne "System.Management.Automation.RemoteException" }) -join "`n"
    if ($code -ne 0) {
        $shown = ($AwsArgs | Select-Object -First 2) -join " "
        throw "aws $shown failed (exit $code): $($text.Trim())"
    }
    return $text.Trim()
}

function Get-KeyPath([string]$KeyNameValue) {
    if (-not [string]::IsNullOrWhiteSpace($KeyPath)) { return $KeyPath }
    if (-not [string]::IsNullOrWhiteSpace($env:NEATSPRINT_KEY_DIR)) {
        return (Join-Path $env:NEATSPRINT_KEY_DIR "$KeyNameValue.pem")
    }
    $keyDir = if (Test-Path -LiteralPath "D:\my\dev\keys") { "D:\my\dev\keys" } else { Join-Path $HOME ".ssh" }
    return (Join-Path $keyDir "$KeyNameValue.pem")
}

function Test-LocalKey([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & ssh-keygen -y -f $Path *> $null
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return ($code -eq 0)
}

function Test-AwsKeyPair([string]$KeyNameValue) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & aws ec2 describe-key-pairs --profile $Profile --region $Region --key-names $KeyNameValue --output json *> $null
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return ($code -eq 0)
}

function Get-MyIp {
    $ip = (Invoke-RestMethod -Uri "https://checkip.amazonaws.com" -TimeoutSec 15).Trim()
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
        throw "Could not determine your public IP address (got '$ip')."
    }
    return $ip
}

function Ensure-KeyPair([string]$KeyNameValue, [string]$KeyPath) {
    $awsHasKey = Test-AwsKeyPair $KeyNameValue
    $localValid = Test-LocalKey $KeyPath

    if ($awsHasKey -and $localValid) {
        Write-Step "Reusing AWS key pair '$KeyNameValue' ($KeyPath)"
        return
    }
    if ($awsHasKey -and -not $localValid) {
        throw ("AWS key pair '$KeyNameValue' already exists, but local private key '$KeyPath' is missing or invalid. " +
            "Restore the matching key, or pass a new -KeyName (for example neatsprint-test-2).")
    }
    if ($localValid) {
        Write-Step "Importing existing local key $KeyPath as AWS key pair '$KeyNameValue'"
        $pub = ((& ssh-keygen -y -f $KeyPath 2>$null) -join "`n").Trim()
        if ($LASTEXITCODE -ne 0 -or -not $pub) { throw "ssh-keygen could not read $KeyPath" }
        $pubFile = [System.IO.Path]::GetTempFileName()
        try {
            [System.IO.File]::WriteAllText($pubFile, $pub + "`n", [System.Text.Encoding]::ASCII)
            $uri = "fileb://" + ($pubFile -replace '\\', '/')
            Invoke-Aws -AwsArgs @("ec2", "import-key-pair", "--key-name", $KeyNameValue, "--public-key-material", $uri) | Out-Null
        } finally {
            Remove-Item -LiteralPath $pubFile -Force -ErrorAction SilentlyContinue
        }
        return
    }

    Write-Step "Creating AWS key pair '$KeyNameValue' -> $KeyPath"
    $dir = Split-Path -Parent $KeyPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $raw = Invoke-Aws -AwsArgs @("ec2", "create-key-pair", "--key-name", $KeyNameValue, "--query", "KeyMaterial", "--output", "json")
    $pem = $raw | ConvertFrom-Json
    $pem = (($pem -replace "`r`n", "`n").Trim()) + "`n"
    [System.IO.File]::WriteAllText($KeyPath, $pem, [System.Text.Encoding]::ASCII)
    & icacls $KeyPath /inheritance:r /grant:r "${env:USERNAME}:(F)" *> $null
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
    $list = New-Object System.Collections.Generic.List[object]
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

function Wait-InstanceRunning([string]$InstanceId, [int]$TimeoutSeconds = 90) {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $instance = Get-Instance -InstanceId $InstanceId
        $state = $instance.State.Name
        if ($state -eq "running") { return $instance }
        if (@("terminated", "shutting-down", "stopping", "stopped") -contains $state) {
            throw "Instance $InstanceId entered state '$state' while starting."
        }
        if ((Get-Date) -ge $deadline) {
            throw "Timed out after $TimeoutSeconds seconds waiting for instance $InstanceId to run (state '$state')."
        }
        Start-Sleep -Seconds 3
    }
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
    $raw = Invoke-Aws -AwsArgs @(
        "ec2", "describe-security-groups",
        "--filters", "Name=group-name,Values=$Name", "Name=vpc-id,Values=$VpcId", "--output", "json"
    )
    $data = $raw | ConvertFrom-Json
    if (-not $data.SecurityGroups -or @($data.SecurityGroups).Count -eq 0) { return $null }
    return @($data.SecurityGroups)[0].GroupId
}

function Ensure-SecurityGroup([string]$VpcId) {
    $sgId = Get-SecurityGroupId -VpcId $VpcId
    if ($sgId) {
        Write-Step "Reusing security group '$Name' ($sgId)"
        return $sgId
    }
    Write-Step "Creating security group '$Name' (SSH only)"
    return (Invoke-Aws -AwsArgs @(
        "ec2", "create-security-group",
        "--group-name", $Name,
        "--description", "NeatSprint dev host (SSH only)",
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
                    "--protocol", "tcp", "--port", 22, "--cidr", $range.CidrIp
                ) | Out-Null
            }
        }
        foreach ($range in @($perm.Ipv6Ranges)) {
            if ($null -eq $range -or -not $range.CidrIpv6) { continue }
            $permJson = ConvertTo-Json -InputObject @(
                @{ IpProtocol = "tcp"; FromPort = 22; ToPort = 22; Ipv6Ranges = @(@{ CidrIpv6 = $range.CidrIpv6 }) }
            ) -Compress -Depth 6
            $permArg = ConvertTo-NativeJsonArgument $permJson
            Invoke-Aws -AwsArgs @(
                "ec2", "revoke-security-group-ingress", "--group-id", $SgId,
                "--ip-permissions", $permArg
            ) | Out-Null
        }
    }
    if ($existing -notcontains $cidr) {
        try {
            Invoke-Aws -AwsArgs @(
                "ec2", "authorize-security-group-ingress", "--group-id", $SgId,
                "--protocol", "tcp", "--port", 22, "--cidr", $cidr
            ) | Out-Null
        } catch {
            if ($_.Exception.Message -notmatch "InvalidPermission\.Duplicate") { throw }
        }
    }
}

foreach ($cmd in @("aws", "ssh", "ssh-keygen")) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        throw "'$cmd' is not installed or not on PATH."
    }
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
    $instance = Get-Instance -InstanceId $instance.InstanceId
    $PublicIp = Get-PublicIp -InstanceId $instance.InstanceId
    $SgId = @($instance.SecurityGroups)[0].GroupId
    $MyIp = Get-MyIp
    Update-SshRule -SgId $SgId -MyIp $MyIp
    Write-Step "SSH ingress on $SgId restricted to $MyIp/32"
}
else {
    Write-Step "No active '$Name' instance; creating a new EC2 dev host"
    $MyIp = Get-MyIp
    $VpcId = Get-DefaultVpc
    $SubnetId = Get-DefaultSubnet -VpcId $VpcId
    $AmiId = Get-UbuntuArm64Ami
    Ensure-KeyPair -KeyNameValue $KeyName -KeyPath $KeyPath
    $SgId = Ensure-SecurityGroup -VpcId $VpcId
    Update-SshRule -SgId $SgId -MyIp $MyIp

    $blockDeviceJson = '[{"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":' + $VolumeSize + ',"VolumeType":"gp3","DeleteOnTermination":true}}]'
    $blockDeviceArg = ConvertTo-NativeJsonArgument $blockDeviceJson
    $spotMarketJson = '{"MarketType":"spot","SpotOptions":{"SpotInstanceType":"one-time","InstanceInterruptionBehavior":"terminate"}}'
    $spotMarketArg = ConvertTo-NativeJsonArgument $spotMarketJson
    $baseArgs = @(
        "ec2", "run-instances",
        "--image-id", $AmiId,
        "--instance-type", $InstanceType,
        "--key-name", $KeyName,
        "--security-group-ids", $SgId,
        "--subnet-id", $SubnetId,
        "--associate-public-ip-address",
        "--metadata-options", "HttpEndpoint=enabled,HttpTokens=required",
        "--block-device-mappings", $blockDeviceArg,
        "--tag-specifications",
        "ResourceType=instance,Tags=[{Key=Name,Value=$Name}]",
        "ResourceType=volume,Tags=[{Key=Name,Value=$Name}]"
    )

    $InstanceId = $null
    if (-not $OnDemand) {
        $spotId = $null
        Write-Step "Requesting a Spot instance ($InstanceType, one-time, terminated on interruption) in $Region"
        try {
            $spotId = (Invoke-Aws -AwsArgs ($baseArgs + @(
                "--instance-market-options", $spotMarketArg,
                "--query", "Instances[0].InstanceId", "--output", "text"
            ))).Trim()
            Write-Step "Spot request returned $spotId; waiting up to $SpotWaitSeconds second(s) for it to run"
            $null = Wait-InstanceRunning -InstanceId $spotId -TimeoutSeconds $SpotWaitSeconds
            $InstanceId = $spotId
            Write-Step "Spot instance $spotId is running"
        } catch {
            Write-Warning "Spot instance is not available or did not start: $($_.Exception.Message)"
            if ($spotId) {
                Write-Step "Cleaning up unsuccessful Spot instance $spotId before falling back to On-Demand"
                try {
                    Invoke-Aws -AwsArgs @("ec2", "terminate-instances", "--instance-ids", $spotId) | Out-Null
                } catch {
                    Write-Warning "Could not terminate Spot instance $spotId`: $($_.Exception.Message)"
                }
                try {
                    Invoke-Aws -AwsArgs @("ec2", "wait", "instance-terminated", "--instance-ids", $spotId) | Out-Null
                } catch { }
            }
            $spotId = $null
        }
    }

    if (-not $InstanceId) {
        if ($OnDemand) {
            Write-Step "Launching On-Demand instance ($InstanceType, $AmiId) in $Region, SSH from $MyIp/32"
        } else {
            Write-Step "Spot not available; launching On-Demand instance ($InstanceType, $AmiId) in $Region, SSH from $MyIp/32"
        }
        $InstanceId = (Invoke-Aws -AwsArgs ($baseArgs + @(
            "--query", "Instances[0].InstanceId", "--output", "text"
        ))).Trim()
        $null = Wait-InstanceRunning -InstanceId $InstanceId -TimeoutSeconds 180
    }
    $instance = Get-Instance -InstanceId $InstanceId
    $PublicIp = Get-PublicIp -InstanceId $InstanceId
}

$marketLabel = if ($instance.InstanceLifecycle -eq "spot") { "spot" } else { "on-demand" }
Write-Host ""
Write-Host "NeatSprint EC2 host is ready for configuration." -ForegroundColor Green
Write-Host "  Instance  : $($instance.InstanceId) ($($instance.State.Name))"
Write-Host "  Market    : $marketLabel"
Write-Host "  Public IP : $PublicIp"
Write-Host "  Key path  : $KeyPath"
Write-Host "  SSH       : ssh -i `"$KeyPath`" ubuntu@$PublicIp"
Write-Host "  Next      : .\Configure-NeatSprintEc2.ps1 -Profile $Profile -Region $Region -Name $Name"
