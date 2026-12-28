# Shared helpers for the NeatSprint local development cleanup/restore scripts.
# Dot-source this file from Remove-NeatSprintDev.ps1 / Restore-NeatSprintDev.ps1.

$script:NsBackupFormat = "ns-secrets"
$script:NsBackupIterations = 200000

function Write-Step {
    param([string]$Message)
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Test-IsElevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Convert-SecureStringToPlainText {
    param([Parameter(Mandatory = $true)][SecureString]$SecureString)
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureString)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringUni($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Read-NewBackupPassword {
    param([string]$Prompt = "Enter encryption password for the local env/keys backup")
    while ($true) {
        $first = Read-Host -Prompt $Prompt -AsSecureString
        $firstPlain = Convert-SecureStringToPlainText $first
        $second = Read-Host -Prompt "Confirm password" -AsSecureString
        $secondPlain = Convert-SecureStringToPlainText $second
        if ([string]::IsNullOrWhiteSpace($firstPlain)) {
            Write-Warning "Password cannot be empty."
            continue
        }
        if ($firstPlain.Length -lt 12) {
            Write-Warning "Use at least 12 characters."
            continue
        }
        if ($firstPlain -cne $secondPlain) {
            Write-Warning "Passwords do not match."
            continue
        }
        return $firstPlain
    }
}

function Read-BackupPassword {
    param([string]$Prompt = "Enter the backup encryption password")
    $secure = Read-Host -Prompt $Prompt -AsSecureString
    return (Convert-SecureStringToPlainText $secure)
}

function Test-BytesEqual {
    param([byte[]]$A, [byte[]]$B)
    if ($A.Length -ne $B.Length) { return $false }
    $diff = 0
    for ($i = 0; $i -lt $A.Length; $i++) {
        $diff = $diff -bor ($A[$i] -bxor $B[$i])
    }
    return ($diff -eq 0)
}

function New-EncryptedBackupFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$Data,
        [Parameter(Mandatory = $true)][string]$Password
    )
    $json = $Data | ConvertTo-Json -Depth 10 -Compress
    $plainBytes = [Text.Encoding]::UTF8.GetBytes($json)
    $salt = New-Object byte[] 16
    $iv = New-Object byte[] 16
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($salt)
        $rng.GetBytes($iv)
    } finally {
        $rng.Dispose()
    }

    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes(
        $Password, $salt, $script:NsBackupIterations,
        [Security.Cryptography.HashAlgorithmName]::SHA256
    )
    try {
        $material = $kdf.GetBytes(64)
    } finally {
        $kdf.Dispose()
    }
    $encKey = New-Object byte[] 32
    $macKey = New-Object byte[] 32
    [Array]::Copy($material, 0, $encKey, 0, 32)
    [Array]::Copy($material, 32, $macKey, 0, 32)

    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.KeySize = 256
        $aes.Mode = [Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $aes.Key = $encKey
        $aes.IV = $iv
        $encryptor = $aes.CreateEncryptor()
        try {
            $cipher = $encryptor.TransformFinalBlock($plainBytes, 0, $plainBytes.Length)
        } finally {
            $encryptor.Dispose()
        }
    } finally {
        $aes.Dispose()
    }

    $macInput = New-Object byte[] ($salt.Length + $iv.Length + $cipher.Length)
    [Array]::Copy($salt, 0, $macInput, 0, $salt.Length)
    [Array]::Copy($iv, 0, $macInput, $salt.Length, $iv.Length)
    [Array]::Copy($cipher, 0, $macInput, $salt.Length + $iv.Length, $cipher.Length)
    $hmac = New-Object Security.Cryptography.HMACSHA256(,$macKey)
    try {
        $mac = $hmac.ComputeHash($macInput)
    } finally {
        $hmac.Dispose()
    }

    $envelope = [ordered]@{
        format     = $script:NsBackupFormat
        version    = 1
        kdf        = "PBKDF2-HMAC-SHA256"
        iterations = $script:NsBackupIterations
        salt       = [Convert]::ToBase64String($salt)
        iv         = [Convert]::ToBase64String($iv)
        ciphertext = [Convert]::ToBase64String($cipher)
        mac        = [Convert]::ToBase64String($mac)
    }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    Set-Content -LiteralPath $Path -Value ($envelope | ConvertTo-Json -Compress) -Encoding ASCII
}

function Read-EncryptedBackupFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Password
    )
    $envelope = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($envelope.format -ne $script:NsBackupFormat) {
        throw "Not a NeatSprint local secrets backup: $Path"
    }
    $iterations = [int]$envelope.iterations
    if ($iterations -lt 100000 -or $iterations -gt 1000000) {
        throw "Backup file has an unexpected KDF iteration count."
    }
    $salt = [Convert]::FromBase64String($envelope.salt)
    $iv = [Convert]::FromBase64String($envelope.iv)
    $cipher = [Convert]::FromBase64String($envelope.ciphertext)
    $mac = [Convert]::FromBase64String($envelope.mac)

    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes(
        $Password, $salt, $iterations,
        [Security.Cryptography.HashAlgorithmName]::SHA256
    )
    try {
        $material = $kdf.GetBytes(64)
    } finally {
        $kdf.Dispose()
    }
    $encKey = New-Object byte[] 32
    $macKey = New-Object byte[] 32
    [Array]::Copy($material, 0, $encKey, 0, 32)
    [Array]::Copy($material, 32, $macKey, 0, 32)

    $macInput = New-Object byte[] ($salt.Length + $iv.Length + $cipher.Length)
    [Array]::Copy($salt, 0, $macInput, 0, $salt.Length)
    [Array]::Copy($iv, 0, $macInput, $salt.Length, $iv.Length)
    [Array]::Copy($cipher, 0, $macInput, $salt.Length + $iv.Length, $cipher.Length)
    $hmac = New-Object Security.Cryptography.HMACSHA256(,$macKey)
    try {
        $expectedMac = $hmac.ComputeHash($macInput)
    } finally {
        $hmac.Dispose()
    }
    if (-not (Test-BytesEqual -A $mac -B $expectedMac)) {
        throw "Backup password is incorrect or the backup file is corrupted."
    }

    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.KeySize = 256
        $aes.Mode = [Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $aes.Key = $encKey
        $aes.IV = $iv
        $decryptor = $aes.CreateDecryptor()
        try {
            $plainBytes = $decryptor.TransformFinalBlock($cipher, 0, $cipher.Length)
        } finally {
            $decryptor.Dispose()
        }
    } finally {
        $aes.Dispose()
    }
    $json = [Text.Encoding]::UTF8.GetString($plainBytes)
    return ($json | ConvertFrom-Json)
}

function Set-OwnerOnlyAcl {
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
    $flags = [Security.AccessControl.InheritanceFlags]::None
    if ($Container) {
        $flags = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
            [Security.AccessControl.InheritanceFlags]::ObjectInherit
    }
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existing in @($acl.Access)) {
        [void]$acl.RemoveAccessRuleSpecific($existing)
    }
    foreach ($sid in @($ownerSid, $adminSid, $systemSid)) {
        $rule = New-Object Security.AccessControl.FileSystemAccessRule(
            $sid,
            [Security.AccessControl.FileSystemRights]::FullControl,
            $flags,
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Get-SecretFilesInWorkspace {
    param([Parameter(Mandatory = $true)][string]$Workspace)
    $results = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Path -LiteralPath $Workspace)) {
        return @()
    }
    foreach ($rel in @(".env", ".env.staging", ".env.local", ".env.production", ".env.development")) {
        $full = Join-Path $Workspace $rel
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            [void]$results.Add($rel)
        }
    }
    foreach ($dirRel in @("infra/keys", "services/neatsprint-desktop/keys")) {
        $dir = Join-Path $Workspace ($dirRel -replace "/", "\")
        if (Test-Path -LiteralPath $dir -PathType Container) {
            $prefixLength = $dir.TrimEnd("\").Length + 1
            Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue |
                ForEach-Object {
                    if ($_.Name -ne ".gitkeep") {
                        $subRel = $_.FullName.Substring($prefixLength).Replace("\", "/")
                        [void]$results.Add("$dirRel/$subRel")
                    }
                }
        }
    }
    $servicesDir = Join-Path $Workspace "services"
    if (Test-Path -LiteralPath $servicesDir -PathType Container) {
        Get-ChildItem -LiteralPath $servicesDir -Directory -Force -ErrorAction SilentlyContinue |
            ForEach-Object {
                foreach ($name in @(".env", ".env.local")) {
                    $serviceEnv = Join-Path $_.FullName $name
                    if (Test-Path -LiteralPath $serviceEnv -PathType Leaf) {
                        [void]$results.Add("services/$($_.Name)/$name")
                    }
                }
            }
    }
    return @($results | Sort-Object -Unique)
}

function Get-WorkspaceSecretEntries {
    param(
        [Parameter(Mandatory = $true)][string]$Workspace,
        [Parameter(Mandatory = $true)][string]$Tag
    )
    $entries = @()
    foreach ($rel in @(Get-SecretFilesInWorkspace -Workspace $Workspace)) {
        $full = Join-Path $Workspace ($rel -replace "/", "\")
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            $bytes = [IO.File]::ReadAllBytes($full)
            $entries += [pscustomobject]@{
                Workspace     = $Tag
                RelativePath  = $rel
                ContentBase64 = [Convert]::ToBase64String($bytes)
            }
        }
    }
    return $entries
}

function Set-AgentWorkspaceAcl {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$AgentAccount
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
    $flags = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
        [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existing in @($acl.Access)) {
        [void]$acl.RemoveAccessRuleSpecific($existing)
    }
    foreach ($pair in @(
        @($ownerSid, [Security.AccessControl.FileSystemRights]::FullControl),
        @($adminSid, [Security.AccessControl.FileSystemRights]::FullControl),
        @($systemSid, [Security.AccessControl.FileSystemRights]::FullControl),
        @($agentSid, [Security.AccessControl.FileSystemRights]::Modify)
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

function Set-AgentWorkspaceOwner {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$AgentAccount
    )
    & "$env:SystemRoot\System32\icacls.exe" $Path /setowner "$env:COMPUTERNAME\$AgentAccount" /T /C /Q | Out-Null
    return ($LASTEXITCODE -eq 0)
}
