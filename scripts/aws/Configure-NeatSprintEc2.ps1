<#
.SYNOPSIS
Configures the NeatSprint development environment on an existing EC2 host over SSH.

.DESCRIPTION
Finds the EC2 instance by tag Name (default neatsprint-test) or -InstanceId, starts it if
stopped, updates its SSH security-group rule for your current public IP, waits for SSH, then
streams setup-ec2-dev.sh (next to this script) to the instance over SSH and executes it.
The shell script installs base packages, Docker/Compose, Python, Node.js 22, uv, GitHub CLI and
OpenCode CLI, clones the repo, generates JWT keys/.env and starts the Docker stack (unless
-NoStack).

By default the script also syncs the laptop's existing GitHub CLI token to the EC2 host (over
SSH stdin) and initializes the private design-doc submodules (plans, conversation log, ADRs),
then copies the laptop's OpenCode provider auth/config so `opencode` can start on EC2 without
re-login. Use -SkipGitHubAuth or -SkipOpenCodeAuth to disable either sync.

Run Create-NeatSprintEc2.ps1 first if the instance does not exist. Uses the `personal` AWS
profile and `ap-south-1` region by default; requires aws, ssh, ssh-keygen on PATH.

.EXAMPLE
  .\Configure-NeatSprintEc2.ps1
  .\Configure-NeatSprintEc2.ps1 -Ref main -NoStack
  .\Configure-NeatSprintEc2.ps1 -InstanceId i-0123456789abcdef0
#>
#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Profile = "personal",
    [string]$Region = "ap-south-1",
    [string]$Name = "neatsprint-test",
    [string]$InstanceId = "",
    [string]$KeyPath = "",
    [string]$Ref = "main",
    [string]$ShellScript = "",
    [switch]$NoStack,
    [switch]$SkipGitHubAuth,
    [switch]$SkipOpenCodeAuth,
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

function Get-Instance([string]$InstanceIdValue) {
    $raw = Invoke-Aws -AwsArgs @("ec2", "describe-instances", "--instance-ids", $InstanceIdValue, "--output", "json")
    $data = $raw | ConvertFrom-Json
    if (-not $data.Reservations) { throw "Instance $InstanceIdValue was not found." }
    return $data.Reservations[0].Instances[0]
}

function Get-PublicIp([string]$InstanceIdValue) {
    for ($i = 0; $i -lt 30; $i++) {
        $ip = Invoke-Aws -AwsArgs @(
            "ec2", "describe-instances", "--instance-ids", $InstanceIdValue,
            "--query", "Reservations[0].Instances[0].PublicIpAddress", "--output", "text"
        )
        if ($ip -and $ip -ne "None") { return $ip }
        Start-Sleep -Seconds 2
    }
    throw "Instance $InstanceIdValue has no public IP address."
}

function Get-MyIp {
    $ip = (Invoke-RestMethod -Uri "https://checkip.amazonaws.com" -TimeoutSec 15).Trim()
    if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
        throw "Could not determine your public IP address (got '$ip')."
    }
    return $ip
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

function Wait-ForSsh([string]$Ip, [string]$KeyFile) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & ssh-keygen -R $Ip *> $null
        for ($i = 0; $i -lt 40; $i++) {
            & ssh -n -T -i $KeyFile -o BatchMode=yes -o IdentitiesOnly=yes -o ConnectTimeout=5 `
                -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR "ubuntu@$Ip" "true" *> $null
            if ($LASTEXITCODE -eq 0) { return }
            Start-Sleep -Seconds 6
        }
    } finally {
        $ErrorActionPreference = $previous
    }
    throw "SSH did not become reachable on $Ip (key $KeyFile)."
}

function Invoke-RemoteSsh {
    param(
        [Parameter(Mandatory = $true)][string]$Ip,
        [Parameter(Mandatory = $true)][string]$KeyFile,
        [Parameter(Mandatory = $true)][string]$Command,
        [string]$StdIn = ""
    )
    $previous = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        if ($StdIn) {
            $output = $StdIn | & ssh -T -i $KeyFile -o BatchMode=yes -o IdentitiesOnly=yes `
                -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 -o ServerAliveCountMax=10 `
                "ubuntu@$Ip" $Command 2>&1
        } else {
            $output = & ssh -n -T -i $KeyFile -o BatchMode=yes -o IdentitiesOnly=yes `
                -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 -o ServerAliveCountMax=10 `
                "ubuntu@$Ip" $Command 2>&1
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    $text = (@($output) | ForEach-Object { "$_" } |
        Where-Object { $_ -and $_.Trim() -ne "System.Management.Automation.RemoteException" }) -join "`n"
    return [pscustomobject]@{ ExitCode = $code; Output = $text.Trim() }
}

foreach ($cmd in @("aws", "ssh", "ssh-keygen")) {
    if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
        throw "'$cmd' is not installed or not on PATH."
    }
}
if ($Ref -notmatch '^[A-Za-z0-9._/-]+$') {
    throw "Invalid -Ref value '$Ref'."
}
if (-not $ShellScript) {
    $ShellScript = Join-Path $PSScriptRoot "setup-ec2-dev.sh"
}
if (-not (Test-Path -LiteralPath $ShellScript)) {
    throw "Shell script not found: $ShellScript"
}

Invoke-Aws -AwsArgs @("sts", "get-caller-identity") | Out-Null
Write-Step "AWS profile '$Profile', region '$Region'"

if ($InstanceId) {
    $instance = Get-Instance -InstanceIdValue $InstanceId
    if ($instance.State.Name -eq "terminated" -or $instance.State.Name -eq "shutting-down") {
        throw "Instance $InstanceId is $($instance.State.Name)."
    }
} else {
    $instances = @(Get-ActiveInstances)
    if ($instances.Count -eq 0) {
        throw "No active instance tagged Name='$Name' found. Run Create-NeatSprintEc2.ps1 first."
    }
    $instance = $instances[0]
    if ($instances.Count -gt 1) {
        Write-Warning "Found $($instances.Count) active '$Name' instances; using newest $($instance.InstanceId)."
    }
}
Write-Step "Using instance $($instance.InstanceId) (state $($instance.State.Name))"

$state = $instance.State.Name
if ($state -eq "stopping") {
    Write-Step "Waiting for $($instance.InstanceId) to finish stopping"
    Invoke-Aws -AwsArgs @("ec2", "wait", "instance-stopped", "--instance-ids", $instance.InstanceId) | Out-Null
    $state = "stopped"
}
if ($state -eq "stopped") {
    Write-Step "Starting instance $($instance.InstanceId)"
    Invoke-Aws -AwsArgs @("ec2", "start-instances", "--instance-ids", $instance.InstanceId) | Out-Null
}
if ($state -ne "running") {
    Invoke-Aws -AwsArgs @("ec2", "wait", "instance-running", "--instance-ids", $instance.InstanceId) | Out-Null
}
$instance = Get-Instance -InstanceIdValue $instance.InstanceId
$PublicIp = Get-PublicIp -InstanceIdValue $instance.InstanceId

if (-not $KeyPath) {
    $keyDir = $env:NEATSPRINT_KEY_DIR
    if ([string]::IsNullOrWhiteSpace($keyDir)) {
        $keyDir = if (Test-Path -LiteralPath "D:\my\dev\keys") { "D:\my\dev\keys" } else { Join-Path $HOME ".ssh" }
    }
    $KeyPath = Join-Path $keyDir "$($instance.KeyName).pem"
}
if (-not (Test-LocalKey $KeyPath)) {
    throw "Private key '$KeyPath' is missing or invalid for key pair '$($instance.KeyName)'."
}

$SgId = @($instance.SecurityGroups)[0].GroupId
$MyIp = Get-MyIp
Update-SshRule -SgId $SgId -MyIp $MyIp
Write-Step "SSH ingress on $SgId restricted to $MyIp/32"

Wait-ForSsh -Ip $PublicIp -KeyFile $KeyPath

$content = [System.IO.File]::ReadAllText($ShellScript, [System.Text.Encoding]::UTF8)
$b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($content))
$remoteArgs = "--ref $Ref"
if ($NoStack) { $remoteArgs += " --no-stack" }
$remoteCmd = "echo $b64 | base64 -d > /tmp/neatsprint-ec2-dev-setup.sh && chmod +x /tmp/neatsprint-ec2-dev-setup.sh && bash /tmp/neatsprint-ec2-dev-setup.sh $remoteArgs"

Write-Step "Configuring the development environment on $PublicIp (first build can take several minutes)"
$previous = $ErrorActionPreference
$ErrorActionPreference = "Continue"
try {
    & ssh -n -T -i $KeyPath -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new `
        -o ServerAliveInterval=30 -o ServerAliveCountMax=10 "ubuntu@$PublicIp" $remoteCmd
    $sshExit = $LASTEXITCODE
} finally {
    $ErrorActionPreference = $previous
}
if ($sshExit -ne 0) {
    throw "Remote development-environment setup failed (exit $sshExit)."
}

# Sync existing laptop GitHub CLI auth so the EC2 agent can pull private design docs and work.
$docsSynced = $false
if (-not $SkipGitHubAuth) {
    $ghCommand = Get-Command gh -ErrorAction SilentlyContinue
    $githubToken = $null
    if ($ghCommand) {
        $previous = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $githubToken = ((& gh auth token 2>$null) | Out-String).Trim()
        } finally {
            $ErrorActionPreference = $previous
        }
    }
    if (-not $githubToken) {
        Write-Warning "No GitHub CLI token available on this laptop; skipped GitHub auth sync and private docs. Run 'gh auth login' locally and rerun, or run gh auth login on EC2 and rerun setup-ec2-dev.sh."
    } else {
        Write-Step "Syncing GitHub CLI auth to EC2 (token sent over SSH stdin; not printed)"
        $gitName = ""
        $gitEmail = ""
        $previous = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $gitName = ((& git config --global user.name 2>$null) | Out-String).Trim()
            $gitEmail = ((& git config --global user.email 2>$null) | Out-String).Trim()
        } finally {
            $ErrorActionPreference = $previous
        }
        $remoteParts = @("gh auth login --with-token >/dev/null", "gh auth setup-git")
        if ($gitName) {
            $gitNameEscaped = $gitName.Replace("'", "'\''")
            $remoteParts += "git config --global user.name '$gitNameEscaped'"
        }
        if ($gitEmail) {
            $gitEmailEscaped = $gitEmail.Replace("'", "'\''")
            $remoteParts += "git config --global user.email '$gitEmailEscaped'"
        }
        $authResult = Invoke-RemoteSsh -Ip $PublicIp -KeyFile $KeyPath -Command ($remoteParts -join " && ") -StdIn $githubToken
        $githubToken = $null
        if ($authResult.ExitCode -ne 0) {
            Write-Warning "GitHub auth sync failed (exit $($authResult.ExitCode)): $($authResult.Output)"
        } else {
            Write-Step "GitHub auth configured on EC2; initializing private design-doc submodules"
            $submoduleCommand = "cd ~/neatsprint-platform && " +
                "git -c submodule.services/neatsprint-docs.update=checkout " +
                "-c submodule.services/neatsprint-website.update=checkout " +
                "-c submodule.services/neatsprint-blogs.update=checkout " +
                "submodule update --init services/neatsprint-docs services/neatsprint-website services/neatsprint-blogs"
            $subResult = Invoke-RemoteSsh -Ip $PublicIp -KeyFile $KeyPath -Command $submoduleCommand
            if ($subResult.ExitCode -ne 0) {
                Write-Warning "Private submodule update failed: $($subResult.Output)"
            } else {
                $docsSynced = $true
                Write-Step "Private design docs are available at ~/neatsprint-platform/services/neatsprint-docs"
            }
        }
    }
}

# Copy local OpenCode provider auth/config so OpenCode on EC2 can start without re-login.
if (-not $SkipOpenCodeAuth) {
    $authPath = Join-Path $HOME ".local\share\opencode\auth.json"
    if (-not (Test-Path -LiteralPath $authPath)) {
        Write-Warning "Local OpenCode auth not found at $authPath; on EC2 run 'opencode' and use /connect once."
    } else {
        $authB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($authPath))
        $authResult = Invoke-RemoteSsh -Ip $PublicIp -KeyFile $KeyPath `
            -Command "umask 077; mkdir -p ~/.local/share/opencode; base64 -d > ~/.local/share/opencode/auth.json" `
            -StdIn $authB64
        $authB64 = $null
        if ($authResult.ExitCode -ne 0) {
            Write-Warning "Could not copy OpenCode auth to EC2: $($authResult.Output)"
        } else {
            $configPath = Join-Path $HOME ".config\opencode\opencode.jsonc"
            if (Test-Path -LiteralPath $configPath) {
                $configB64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($configPath))
                $null = Invoke-RemoteSsh -Ip $PublicIp -KeyFile $KeyPath `
                    -Command "umask 077; mkdir -p ~/.config/opencode; base64 -d > ~/.config/opencode/opencode.jsonc" `
                    -StdIn $configB64
                $configB64 = $null
            }
            Write-Step "Copied OpenCode provider auth to EC2 (~/.local/share/opencode/auth.json, mode 600)"
        }
    }
}

Write-Host ""
Write-Host "NeatSprint EC2 development environment is ready." -ForegroundColor Green
Write-Host "  Instance : $($instance.InstanceId)"
Write-Host "  Public IP: $PublicIp"
Write-Host "  SSH      : ssh -i `"$KeyPath`" ubuntu@$PublicIp"
Write-Host "  Repo     : ~/neatsprint-platform"
Write-Host "  OpenCode : ssh -t -i `"$KeyPath`" ubuntu@$PublicIp `"cd ~/neatsprint-platform && opencode`""
$docsMessage = if ($docsSynced) {
    "~/neatsprint-platform/services/neatsprint-docs (conversation log, plans, ADRs)"
} elseif ($SkipGitHubAuth) {
    "private docs skipped (-SkipGitHubAuth)"
} else {
    "private docs not synced; authenticate gh on EC2 and initialize submodules"
}
Write-Host ("  Docs     : {0}" -f $docsMessage)
if (-not $NoStack) {
    Write-Host "  Tunnel   :"
    Write-Host "    ssh -i `"$KeyPath`" -N -L 3000:127.0.0.1:3000 -L 8000:127.0.0.1:8000 -L 8025:127.0.0.1:8025 -L 8089:127.0.0.1:8089 -L 9001:127.0.0.1:9001 ubuntu@$PublicIp"
    Write-Host "  Web      : http://localhost:3000"
    Write-Host "  API      : http://localhost:8000/api/v1"
}
