<#
.SYNOPSIS
    Offline standalone installer for Microsoft .NET Framework 3.5 (includes .NET 2.0 and 3.0)
    targeting Windows 11 26H2 (Build 10.0.26300.1 and Germanium 26100/26200/26300 builds).

.DESCRIPTION
    Installs Microsoft .NET Framework 3.5 completely offline using the bundled official
    Microsoft-signed Feature on Demand (FoD) packages in .\sxs\, without contacting
    Windows Update, WSUS, or any external servicing channel server.

    Why this works on Windows 11 26H2 (10.0.26300.1):
    - Windows 11 26H2 (26300) shares the Germanium (26100.1) servicing baseline and retains
      NetFx3 as a native Windows Feature on Demand (unlike 26H1 / Build 28000+ Bromine,
      whose standalone .exe installer rejects Build 26300 with 0x81F40001).
    - Windows 11 26H2's signed FoD metadata (DesktopTargetCompDB_FOD_Neutral.xml) references
      Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab (10.0.26100.1,
      71,321,276 bytes, SHA-256 dc3af93af5c64dc115409437d31018baf2c3c46167806a599124bc905ae512f6).
    - All required CAB payloads and FoD metadata are bundled locally in .\sxs\.

.PARAMETER Quiet
    Run unattended without interactive prompts. Never triggers UAC; requires elevation beforehand.

.PARAMETER NoRestart
    Do not restart automatically (default behavior; DISM always receives /NoRestart).
    Returns exit code 3010 if a reboot is required to finish enabling the feature.

.PARAMETER VerifyOnly
    Verify OS compatibility, payload presence, SHA-256 hashes, Authenticode signatures,
    and current .NET Framework 3.5 installation state without modifying the system.

.PARAMETER Force
    Bypass OS build range warnings (still enforces 64-bit x64 architecture).

.PARAMETER EnableWcfActivation
    Also enable WCF-HTTP-Activation and WCF-NonHTTP-Activation after installing NetFx3.

.PARAMETER SkipSignatureCheck
    Skip Authenticode signature inspection (SHA-256 cryptographic hashes are still verified).

.PARAMETER LogPath
    Optional path for the installer log file. Defaults to %TEMP%\NetFx35-26H2-Install_<timestamp>.log.

.EXAMPLE
    .\Install-NetFx35.ps1

.EXAMPLE
    .\Install-NetFx35.ps1 -Quiet -NoRestart

.EXAMPLE
    .\Install-NetFx35.ps1 -VerifyOnly
#>

[CmdletBinding()]
param(
    [switch]$Quiet,
    [switch]$NonInteractive,
    [switch]$NoRestart,
    [switch]$VerifyOnly,
    [switch]$Force,
    [switch]$EnableWcfActivation,
    [switch]$SkipSignatureCheck,
    [string]$SourceDir,
    [string]$LogPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Detect PDQ Deploy / non-interactive service context (Session 0)
$IsPdqRunner = (($PSScriptRoot -match 'AdminArsenal\\PDQDeployRunner') -or ((Get-Location).Path -match 'AdminArsenal\\PDQDeployRunner'))
$IsNonInteractive = $NonInteractive.IsPresent -or $Quiet.IsPresent -or $IsPdqRunner -or (-not [Environment]::UserInteractive)

# ---------------------------------------------------------------------------
# Constants: Official Microsoft-signed Germanium (26100.1 / 26200 / 26300) CABs
# ---------------------------------------------------------------------------
$PrimaryCabName = 'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab'

$ExpectedPrimaryCabParts = [ordered]@{
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part01' = @{
        Size   = 20000000
        Sha256 = 'F7B4A73C75509FEF01B817EF01C2E111AE6B50C3644A405156FB03ECE2764C6D'
    }
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part02' = @{
        Size   = 20000000
        Sha256 = 'D53FD924F9830972D50BDB32061E733A2FEE47770863873D1B354CA0F8107C16'
    }
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part03' = @{
        Size   = 20000000
        Sha256 = '634E994F347EE475BEFAADB8D9CF1E999EA60FC49198C793F21EC4F4617AB4D3'
    }
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part04' = @{
        Size   = 11321276
        Sha256 = 'AD421CEE51F2D2DA306D818324FC9A2B8A9DC7E4B951761A19CDC6D14AF42BC8'
    }
}

$ExpectedPayloads = [ordered]@{
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab' = @{
        Size     = 71321276
        Sha256   = 'DC3AF93AF5C64DC115409437D31018BAF2C3C46167806A599124BC905AE512F6'
        Required = $true
    }
    'FoDMetadata_Client.cab' = @{
        Size     = 510772
        Sha256   = 'B825461369A531E76F3DDA84840EC457D5F8062AFD84381DD40938F69A60305B'
        Required = $true
    }
    'Microsoft-Windows-FodMetadataServicing-Desktop-CompDB-Package.cab' = @{
        Size     = 190093
        Sha256   = '39C9527D88477A738956DBCE0B585438E863EFF89697024FA368DFA7D27B1709'
        Required = $false
    }
    'Microsoft-Windows-FodMetadataServicing-Desktop-Metadata-Package.cab' = @{
        Size     = 461137
        Sha256   = '2740089222B96AB1DAFF3DD7067C638BD1C010B0B81A41159490395CB4539470'
        Required = $false
    }
}

# ---------------------------------------------------------------------------
# Ensure native 64-bit PowerShell if launched from 32-bit host on 64-bit OS
# ---------------------------------------------------------------------------
if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
    $sysnativePs = Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    if (Test-Path -LiteralPath $sysnativePs) {
        $relaunchArgs = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
        if ($Quiet)               { $relaunchArgs += '-Quiet' }
        if ($NonInteractive)      { $relaunchArgs += '-NonInteractive' }
        if ($NoRestart)           { $relaunchArgs += '-NoRestart' }
        if ($VerifyOnly)          { $relaunchArgs += '-VerifyOnly' }
        if ($Force)               { $relaunchArgs += '-Force' }
        if ($EnableWcfActivation) { $relaunchArgs += '-EnableWcfActivation' }
        if ($SkipSignatureCheck)  { $relaunchArgs += '-SkipSignatureCheck' }
        if ($SourceDir)           { $relaunchArgs += @('-SourceDir', "`"$SourceDir`"") }
        if ($LogPath)             { $relaunchArgs += @('-LogPath', "`"$LogPath`"") }

        $proc = Start-Process -FilePath $sysnativePs -ArgumentList $relaunchArgs -Wait -NoNewWindow -PassThru
        exit $proc.ExitCode
    }
}

# ---------------------------------------------------------------------------
# Logging Setup
# ---------------------------------------------------------------------------
$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $LogPath = Join-Path $env:TEMP "NetFx35-26H2-Install_$timestamp.log"
}
$logDir = Split-Path -Path $LogPath -Parent
if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
$DismLogPath = [System.IO.Path]::ChangeExtension($LogPath, '.dism.log')

function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'STEP')][string]$Level = 'INFO'
    )
    $line = '[{0}] [{1,-5}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    try {
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    } catch {
        # Best effort if log location is read-only
    }
    if (-not $Quiet -or $Level -eq 'ERROR') {
        if ($IsNonInteractive) {
            try {
                [Console]::WriteLine($line)
            } catch {
                Write-Host $line
            }
        } else {
            $color = switch ($Level) {
                'OK'    { 'Green' }
                'WARN'  { 'Yellow' }
                'ERROR' { 'Red' }
                'STEP'  { 'Cyan' }
                default { 'Gray' }
            }
            Write-Host $line -ForegroundColor $color
        }
    }
}

function Test-IsAdministrator {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-OsInfo {
    $cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $build = 0
    [void][int]::TryParse([string]$cv.CurrentBuildNumber, [ref]$build)
    $ubr = 0
    if ($null -ne $cv.PSObject.Properties['UBR']) {
        [void][int]::TryParse([string]$cv.UBR, [ref]$ubr)
    }
    $displayVer = if ($null -ne $cv.PSObject.Properties['DisplayVersion']) { [string]$cv.DisplayVersion } else { 'Unknown' }
    $editionId  = if ($null -ne $cv.PSObject.Properties['EditionID']) { [string]$cv.EditionID } else { 'Unknown' }
    $arch = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }

    return [PSCustomObject]@{
        ProductName    = [string]$cv.ProductName
        DisplayVersion = $displayVer
        EditionID      = $editionId
        Build          = $build
        UBR            = $ubr
        FullVersion    = "10.0.$build.$ubr"
        Architecture   = $arch
        Is64BitOS      = [Environment]::Is64BitOperatingSystem
    }
}

function Get-NetFx35RegistryState {
    $keyPath = 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v3.5'
    if (-not (Test-Path -LiteralPath $keyPath)) {
        return [PSCustomObject]@{ Installed = $false; Version = $null; SP = $null }
    }
    $props = Get-ItemProperty -LiteralPath $keyPath
    $installed = ($null -ne $props.PSObject.Properties['Install']) -and ([int]$props.Install -eq 1)
    $version   = if ($null -ne $props.PSObject.Properties['Version']) { [string]$props.Version } else { $null }
    $sp        = if ($null -ne $props.PSObject.Properties['SP']) { [int]$props.SP } else { $null }
    return [PSCustomObject]@{
        Installed = $installed
        Version   = $version
        SP        = $sp
    }
}

function Invoke-Dism {
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$Description
    )
    $dismExe = Join-Path $env:SystemRoot 'System32\dism.exe'
    $allArgs = $Arguments + @("/LogPath:`"$DismLogPath`"")
    Write-Log -Level 'STEP' -Message "$Description"
    Write-Log -Level 'INFO' -Message ("Command: dism.exe " + ($allArgs -join ' '))

    $stdoutFile = Join-Path $env:TEMP ("dism_out_{0}.txt" -f ([Guid]::NewGuid().ToString('N')))
    $stderrFile = Join-Path $env:TEMP ("dism_err_{0}.txt" -f ([Guid]::NewGuid().ToString('N')))
    try {
        $proc = Start-Process -FilePath $dismExe `
                              -ArgumentList $allArgs `
                              -Wait `
                              -NoNewWindow `
                              -PassThru `
                              -RedirectStandardOutput $stdoutFile `
                              -RedirectStandardError $stderrFile

        $outputLines = @()
        if (Test-Path -LiteralPath $stdoutFile) {
            $outputLines += Get-Content -LiteralPath $stdoutFile -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $stderrFile) {
            $outputLines += Get-Content -LiteralPath $stderrFile -ErrorAction SilentlyContinue
        }

        foreach ($l in $outputLines) {
            if ([string]::IsNullOrWhiteSpace($l)) { continue }
            $trimmed = $l.Trim()
            if ($trimmed -notmatch '^\[=*.*%.*\]$') {
                Add-Content -LiteralPath $LogPath -Value ("  [DISM] $trimmed") -Encoding UTF8 -ErrorAction SilentlyContinue
                if (-not $Quiet) {
                    if ($IsNonInteractive) {
                        try { [Console]::WriteLine("  $trimmed") } catch { Write-Host "  $trimmed" }
                    } else {
                        Write-Host "  $trimmed" -ForegroundColor DarkGray
                    }
                }
            }
        }

        return [PSCustomObject]@{
            ExitCode = $proc.ExitCode
            Output   = (($outputLines | Where-Object { $null -ne $_ }) -join "`n")
        }
    } finally {
        Remove-Item -LiteralPath $stdoutFile -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stderrFile -Force -ErrorAction SilentlyContinue
    }
}

function Get-NetFx3FeatureState {
    $res = Invoke-Dism -Arguments @('/Online', '/English', '/Get-FeatureInfo', '/FeatureName:NetFx3') `
                       -Description 'Querying Windows Optional Feature state for NetFx3'
    if ($res.ExitCode -ne 0) {
        return [PSCustomObject]@{ QuerySucceeded = $false; State = 'Unknown'; ExitCode = $res.ExitCode }
    }
    $state = 'Unknown'
    if ($res.Output -match 'State\s*:\s*([^\r\n]+)') {
        $state = $Matches[1].Trim()
    }
    return [PSCustomObject]@{ QuerySucceeded = $true; State = $state; ExitCode = 0 }
}

function Format-DismError {
    param([int]$Code)
    $unsigned = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$Code), 0)
    $hex = '0x{0:X8}' -f $unsigned
    $desc = switch ($hex) {
        '0x00000000' { 'Success' }
        '0x00000BC2' { 'Success - Reboot required to complete installation (ERROR_SUCCESS_REBOOT_REQUIRED)' }
        '0x00000005' { 'Access denied - Run as Administrator' }
        '0x000002E4' { 'Elevation required - Run as Administrator' }
        '0x800F081F' { 'CBS_E_SOURCE_MISSING - Source files not found or component store mismatch' }
        '0x800F080C' { 'CBS_E_UNKNOWN_UPDATE - NetFx3 feature is not present in this Windows image' }
        '0x800F081E' { 'CBS_E_NOT_APPLICABLE - Package is not applicable to this OS version/architecture' }
        '0x800F0954' { 'CBS_E_INVALID_WINDOWS_UPDATE_COUNT / WSUS or servicing policy blocked lookup' }
        '0x800F0950' { 'CBS_E_DOWNLOAD_FAILURE - Windows Update servicing channel download failed' }
        '0x800F0906' { 'CBS_E_DOWNLOAD_FAILURE - Unable to contact source server' }
        '0x80070002' { 'ERROR_FILE_NOT_FOUND - A required file was not found' }
        '0x80070003' { 'ERROR_PATH_NOT_FOUND - A required path was not found' }
        default      { 'See DISM log for details' }
    }
    return "$Code ($hex): $desc"
}

function Test-PayloadIntegrity {
    param([Parameter(Mandatory)][string]$SxsDirectory)

    Write-Log -Level 'STEP' -Message "Verifying offline source payload in: $SxsDirectory"
    if (-not (Test-Path -LiteralPath $SxsDirectory -PathType Container)) {
        Write-Log -Level 'ERROR' -Message "Source directory not found: $SxsDirectory"
        return $false
    }

    $allValid = $true
    foreach ($fileName in $ExpectedPayloads.Keys) {
        $spec = $ExpectedPayloads[$fileName]
        $fullPath = Join-Path $SxsDirectory $fileName

        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            if ($spec.Required) {
                Write-Log -Level 'ERROR' -Message "Missing required payload file: $fileName"
                $allValid = $false
            } else {
                Write-Log -Level 'WARN' -Message "Optional metadata file not present: $fileName"
            }
            continue
        }

        $fileInfo = Get-Item -LiteralPath $fullPath
        if ($fileInfo.Length -ne $spec.Size) {
            Write-Log -Level 'ERROR' -Message ("Size mismatch for {0}: expected {1} bytes, got {2} bytes" -f $fileName, $spec.Size, $fileInfo.Length)
            $allValid = $false
            continue
        }

        $hash = (Get-FileHash -LiteralPath $fullPath -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($hash -ne $spec.Sha256) {
            Write-Log -Level 'ERROR' -Message ("SHA-256 mismatch for {0}`n  Expected: {1}`n  Actual  : {2}" -f $fileName, $spec.Sha256, $hash)
            $allValid = $false
            continue
        }

        Write-Log -Level 'OK' -Message ("Verified {0} ({1:N0} bytes, SHA-256 OK)" -f $fileName, $fileInfo.Length)

        if (-not $SkipSignatureCheck -and $fileName -eq $PrimaryCabName) {
            try {
                $sig = Get-AuthenticodeSignature -LiteralPath $fullPath
                if ($sig.Status -eq 'Valid') {
                    Write-Log -Level 'OK' -Message ("Authenticode signature valid: {0}" -f $sig.SignerCertificate.Subject)
                } elseif ($sig.Status -eq 'UnknownError' -and $null -ne $sig.SignerCertificate -and $sig.SignerCertificate.Subject -match 'Microsoft') {
                    Write-Log -Level 'INFO' -Message ("Authenticode signer confirmed ({0}); online revocation check unavailable offline (expected)." -f $sig.SignerCertificate.Subject)
                } elseif ($sig.Status -in @('HashMismatch', 'NotSigned', 'NotTrusted')) {
                    Write-Log -Level 'ERROR' -Message ("Authenticode signature check failed for {0}: {1}" -f $fileName, $sig.Status)
                    $allValid = $false
                } else {
                    Write-Log -Level 'WARN' -Message ("Authenticode signature status for {0}: {1}" -f $fileName, $sig.Status)
                }
            } catch {
                Write-Log -Level 'WARN' -Message ("Could not evaluate Authenticode signature offline: {0}" -f $_.Exception.Message)
            }
        }
    }

    return $allValid
}

function Resolve-PayloadDirectory {
    param([string]$ExplicitSourceDir)

    $candidates = New-Object System.Collections.Generic.List[string]
    $roots = @()
    if (-not [string]::IsNullOrWhiteSpace($ExplicitSourceDir)) { $roots += $ExplicitSourceDir.Trim().Trim('"').TrimEnd('\') }
    if (-not [string]::IsNullOrWhiteSpace($env:NETFX35_SOURCE)) { $roots += $env:NETFX35_SOURCE.Trim().Trim('"').TrimEnd('\') }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $roots += $PSScriptRoot.TrimEnd('\') }
    $cwd = (Get-Location).Path.TrimEnd('\')
    if (-not [string]::IsNullOrWhiteSpace($cwd)) { $roots += $cwd }

    foreach ($r in $roots) {
        if (-not $candidates.Contains((Join-Path $r 'sxs'))) { $candidates.Add((Join-Path $r 'sxs')) }
        if (-not $candidates.Contains($r))                    { $candidates.Add($r) }
    }

    $firstPartName = ($ExpectedPrimaryCabParts.Keys | Select-Object -First 1)
    foreach ($dir in $candidates) {
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
        $hasCab   = Test-Path -LiteralPath (Join-Path $dir $PrimaryCabName) -PathType Leaf
        $hasPart1 = Test-Path -LiteralPath (Join-Path $dir $firstPartName) -PathType Leaf
        if ($hasCab -or $hasPart1) {
            return $dir.TrimEnd('\')
        }
    }

    Write-Log -Level 'ERROR' -Message 'Could not locate NetFx3 offline payload (.cab or .cab.part01) in any searched directory:'
    foreach ($dir in $candidates) {
        Write-Log -Level 'ERROR' -Message "  - $dir"
    }
    return $null
}

function Get-LocalStagingRoot {
    param([bool]$Elevated)
    # Prefer C:\Windows\Temp when elevated: local, space-free, and always readable by TrustedInstaller (TiWorker.exe)
    if ($Elevated) {
        $winTemp = Join-Path $env:SystemRoot 'Temp'
        if (Test-Path -LiteralPath $winTemp -PathType Container) {
            return $winTemp
        }
    }
    return $env:TEMP
}

function Initialize-OfflineSource {
    param(
        [Parameter(Mandatory)][string]$SourceSxsDirectory,
        [bool]$Elevated = $false
    )

    if (-not (Test-Path -LiteralPath $SourceSxsDirectory -PathType Container)) {
        Write-Log -Level 'ERROR' -Message "Source directory not found: $SourceSxsDirectory"
        return $null
    }

    $isUncPath = $SourceSxsDirectory.StartsWith('\\')
    $directCab = Join-Path $SourceSxsDirectory $PrimaryCabName
    $stagingBase = Get-LocalStagingRoot -Elevated:$Elevated

    if (Test-Path -LiteralPath $directCab -PathType Leaf) {
        if (-not $isUncPath) {
            return [PSCustomObject]@{
                SourceDir   = $SourceSxsDirectory.TrimEnd('\')
                IsTemporary = $false
            }
        }
        # Copy UNC payloads locally so TiWorker.exe (SYSTEM/TrustedInstaller) never hits SMB Access Denied
        $stagingDir = Join-Path $stagingBase ("NetFx35-26H2-Sxs_{0}" -f ([Guid]::NewGuid().ToString('N')))
        New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null
        Write-Log -Level 'STEP' -Message "Staging UNC payloads locally for TrustedInstaller access: $stagingDir"
        foreach ($fileName in $ExpectedPayloads.Keys) {
            $srcFile = Join-Path $SourceSxsDirectory $fileName
            if (Test-Path -LiteralPath $srcFile -PathType Leaf) {
                Copy-Item -LiteralPath $srcFile -Destination (Join-Path $stagingDir $fileName) -Force
            }
        }
        return [PSCustomObject]@{
            SourceDir   = $stagingDir.TrimEnd('\')
            IsTemporary = $true
        }
    }

    Write-Log -Level 'STEP' -Message "Detected split NetFx3 payload parts (.part01-.part04) in '$SourceSxsDirectory'; verifying and reassembling offline..."

    $partPaths = @()
    foreach ($partName in $ExpectedPrimaryCabParts.Keys) {
        $spec = $ExpectedPrimaryCabParts[$partName]
        $partPath = Join-Path $SourceSxsDirectory $partName
        if (-not (Test-Path -LiteralPath $partPath -PathType Leaf)) {
            Write-Log -Level 'ERROR' -Message "Missing split payload part: $partName"
            return $null
        }
        $info = Get-Item -LiteralPath $partPath
        if ($info.Length -ne $spec.Size) {
            Write-Log -Level 'ERROR' -Message ("Size mismatch for {0}: expected {1} bytes, got {2} bytes" -f $partName, $spec.Size, $info.Length)
            return $null
        }
        $partHash = (Get-FileHash -LiteralPath $partPath -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($partHash -ne $spec.Sha256) {
            Write-Log -Level 'ERROR' -Message ("SHA-256 mismatch for {0}`n  Expected: {1}`n  Actual  : {2}" -f $partName, $spec.Sha256, $partHash)
            return $null
        }
        Write-Log -Level 'OK' -Message ("Verified split part {0} ({1:N0} bytes, SHA-256 OK)" -f $partName, $info.Length)
        $partPaths += $partPath
    }

    $stagingDir = Join-Path $stagingBase ("NetFx35-26H2-Sxs_{0}" -f ([Guid]::NewGuid().ToString('N')))
    New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

    # Copy supporting metadata CABs into the staging source directory
    foreach ($fileName in $ExpectedPayloads.Keys) {
        if ($fileName -eq $PrimaryCabName) { continue }
        $srcMeta = Join-Path $SourceSxsDirectory $fileName
        if (Test-Path -LiteralPath $srcMeta -PathType Leaf) {
            Copy-Item -LiteralPath $srcMeta -Destination (Join-Path $stagingDir $fileName) -Force
        }
    }

    # Stream-concatenate .part01..part04 into the reassembled CAB
    $reassembledCab = Join-Path $stagingDir $PrimaryCabName
    $outStream = [System.IO.File]::Create($reassembledCab)
    try {
        foreach ($p in $partPaths) {
            $inStream = [System.IO.File]::OpenRead($p)
            try {
                $inStream.CopyTo($outStream)
            } finally {
                $inStream.Dispose()
            }
        }
    } finally {
        $outStream.Dispose()
    }

    Write-Log -Level 'OK' -Message "Reassembled $PrimaryCabName into local offline staging folder: $stagingDir"
    return [PSCustomObject]@{
        SourceDir   = $stagingDir.TrimEnd('\')
        IsTemporary = $true
    }
}

function Test-NetFx35RuntimeFiles {
    $expectedFiles = @(
        (Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v2.0.50727\mscorwks.dll'),
        (Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v2.0.50727\mscorwks.dll'),
        (Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v3.5\csc.exe'),
        (Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v3.5\csc.exe')
    )
    $missing = @()
    foreach ($p in $expectedFiles) {
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
            $missing += $p
        }
    }
    return [PSCustomObject]@{
        AllPresent = ($missing.Count -eq 0)
        Missing    = $missing
    }
}

# ===========================================================================
# MAIN EXECUTION
# ===========================================================================
$TempStagingDir = $null
try {
    Write-Log -Level 'STEP' -Message '=== Microsoft .NET Framework 3.5 Offline Standalone Installer (Windows 11 26H2 / 10.0.26300) ==='
    Write-Log -Level 'INFO' -Message "Installer Log : $LogPath"
    Write-Log -Level 'INFO' -Message "DISM Log      : $DismLogPath"
    if ($IsPdqRunner) {
        Write-Log -Level 'INFO' -Message 'Execution Mode: PDQ Deploy (non-interactive unattended)'
    } elseif ($IsNonInteractive) {
        Write-Log -Level 'INFO' -Message 'Execution Mode: Non-interactive unattended'
    }

    # 1. Inspect target OS
    $os = Get-OsInfo
    Write-Log -Level 'INFO' -Message ("Detected OS   : {0} {1} ({2}), Build {3}, Arch {4}" -f $os.ProductName, $os.DisplayVersion, $os.EditionID, $os.FullVersion, $os.Architecture)

    if (-not $os.Is64BitOS -or $os.Architecture -ne 'AMD64') {
        Write-Log -Level 'ERROR' -Message ("Unsupported CPU architecture '{0}'. This offline package contains x64 (amd64) Microsoft-signed payloads." -f $os.Architecture)
        exit 216
    }

    if ($os.Build -ge 28000) {
        $msg = "Detected Build $($os.Build) (Windows 11 26H1 / Bromine or newer). On Build 28000+, Microsoft removed NetFx3 as a Windows Feature on Demand; use Microsoft's 26H1 standalone installer instead."
        if (-not $Force) {
            Write-Log -Level 'ERROR' -Message "$msg (Pass -Force to override.)"
            exit 1150
        }
        Write-Log -Level 'WARN' -Message "$msg Continuing because -Force was specified."
    } elseif ($os.Build -lt 26100 -or $os.Build -ge 26400) {
        $msg = "Detected Build $($os.Build), which is outside the Germanium 24H2/25H2/26H2 servicing family (26100-26399) matching the bundled 10.0.26100.1 CABs."
        if (-not $Force) {
            Write-Log -Level 'ERROR' -Message "$msg (Pass -Force to override.)"
            exit 1150
        }
        Write-Log -Level 'WARN' -Message "$msg Continuing because -Force was specified."
    } else {
        Write-Log -Level 'OK' -Message ("OS Build {0} is compatible with the Germanium 10.0.26100.1 NetFx3 FoD payload." -f $os.FullVersion)
    }

    # 2. Require Administrator privileges before staging if installing
    $isAdmin = Test-IsAdministrator
    if (-not $VerifyOnly -and -not $isAdmin) {
        if ($IsNonInteractive) {
            Write-Log -Level 'ERROR' -Message 'Administrator privileges are required in unattended/PDQ mode. Configure deployment to run as Local System or an Administrator Deploy User.'
            exit 5
        }
        Write-Log -Level 'WARN' -Message 'Not running as Administrator. Requesting UAC elevation...'
        $elevArgs = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
        if ($NoRestart)           { $elevArgs += '-NoRestart' }
        if ($Force)               { $elevArgs += '-Force' }
        if ($EnableWcfActivation) { $elevArgs += '-EnableWcfActivation' }
        if ($SkipSignatureCheck)  { $elevArgs += '-SkipSignatureCheck' }
        if ($SourceDir)           { $elevArgs += @('-SourceDir', "`"$SourceDir`"") }
        $elevArgs += @('-LogPath', "`"$LogPath`"")

        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $elevProc = Start-Process -FilePath $psExe -ArgumentList $elevArgs -Verb RunAs -Wait -PassThru
        exit $elevProc.ExitCode
    }

    # 3. Locate and prepare offline source (supports SourceDir, sxs subfolder, or flat PDQ exec folder)
    $repoSxsDir = Resolve-PayloadDirectory -ExplicitSourceDir $SourceDir
    if ([string]::IsNullOrWhiteSpace($repoSxsDir)) {
        Write-Log -Level 'ERROR' -Message 'Offline source payload directory could not be resolved. In PDQ Deploy, check "Include Entire Directory" on your Install Step or pass -SourceDir.'
        exit 2
    }
    Write-Log -Level 'INFO' -Message "Payload Source: $repoSxsDir"

    $staged = Initialize-OfflineSource -SourceSxsDirectory $repoSxsDir -Elevated:$isAdmin
    if ($null -eq $staged) {
        Write-Log -Level 'ERROR' -Message 'Failed to prepare offline source payload. Aborting.'
        exit 13
    }
    if ($staged.IsTemporary) {
        $TempStagingDir = $staged.SourceDir
    }
    $sxsDir = $staged.SourceDir
    $primaryCabPath = Join-Path $sxsDir $PrimaryCabName

    if (-not (Test-PayloadIntegrity -SxsDirectory $sxsDir)) {
        Write-Log -Level 'ERROR' -Message 'Offline payload verification failed. Aborting installation.'
        exit 13
    }

    # 4. Check current .NET 3.5 state
    $regState = Get-NetFx35RegistryState
    $rtFiles  = Test-NetFx35RuntimeFiles

    if ($VerifyOnly) {
        Write-Log -Level 'STEP' -Message 'Running in -VerifyOnly mode (no system modifications will be made).'
        Write-Log -Level 'INFO' -Message ("Registry NDP\v3.5 : Installed={0}, Version={1}, SP={2}" -f $regState.Installed, $regState.Version, $regState.SP)
        Write-Log -Level 'INFO' -Message ("Runtime binaries  : AllPresent={0}" -f $rtFiles.AllPresent)
        if ($isAdmin) {
            $feat = Get-NetFx3FeatureState
            Write-Log -Level 'INFO' -Message ("DISM NetFx3 state : {0}" -f $feat.State)
        } else {
            Write-Log -Level 'INFO' -Message 'DISM NetFx3 state : Skipped (run elevated to query DISM).'
        }
        Write-Log -Level 'OK' -Message 'Verification completed successfully.'
        exit 0
    }

    # 5. Pre-flight check: Is NetFx3 already installed and enabled?
    $preFeature = Get-NetFx3FeatureState
    Write-Log -Level 'INFO' -Message ("Current state: DISM NetFx3='{0}', Registry Installed={1}, RuntimeFiles={2}" -f $preFeature.State, $regState.Installed, $rtFiles.AllPresent)
    if ($preFeature.State -eq 'Enabled' -and $regState.Installed -and $rtFiles.AllPresent) {
        Write-Log -Level 'OK' -Message '.NET Framework 3.5 is already installed and enabled on this machine.'
        if ($EnableWcfActivation) {
            Write-Log -Level 'STEP' -Message 'Enabling optional WCF activation features offline...'
            foreach ($wcfFeat in @('WCF-HTTP-Activation', 'WCF-NonHTTP-Activation')) {
                $wcfRes = Invoke-Dism -Arguments @('/Online', '/Enable-Feature', "/FeatureName:$wcfFeat", '/All', "/Source:`"$sxsDir`"", '/LimitAccess', '/NoRestart') `
                                      -Description "Enabling $wcfFeat offline"
                if ($wcfRes.ExitCode -notin @(0, 3010)) {
                    Write-Log -Level 'WARN' -Message ("Optional feature $wcfFeat returned: " + (Format-DismError $wcfRes.ExitCode))
                }
            }
        }
        exit 0
    }

    # 6. Offline Installation Pipeline (Zero servicing channel / WU access)
    $installSucceeded = $false
    $rebootRequired   = $false
    $lastExitCode     = 1

    # Stage 1: Standard offline Enable-Feature with /LimitAccess
    $stage1 = Invoke-Dism -Arguments @(
        '/Online',
        '/Enable-Feature',
        '/FeatureName:NetFx3',
        '/All',
        "/Source:`"$sxsDir`"",
        '/LimitAccess',
        '/NoRestart'
    ) -Description 'Stage 1/3: Enabling NetFx3 offline via DISM /Enable-Feature (/LimitAccess)'

    $lastExitCode = $stage1.ExitCode
    if ($stage1.ExitCode -in @(0, 3010)) {
        $installSucceeded = $true
        if ($stage1.ExitCode -eq 3010) { $rebootRequired = $true }
        Write-Log -Level 'OK' -Message ('Stage 1 succeeded: ' + (Format-DismError $stage1.ExitCode))
    } else {
        Write-Log -Level 'WARN' -Message ('Stage 1 did not succeed: ' + (Format-DismError $stage1.ExitCode))
        Write-Log -Level 'INFO' -Message 'Falling back to direct offline CBS package staging (/Add-Package)...'
    }

    # Stage 2: Direct offline CAB injection via /Add-Package (completely bypasses WU/WSUS & FoD source resolution)
    if (-not $installSucceeded) {
        $stage2a = Invoke-Dism -Arguments @(
            '/Online',
            '/Add-Package',
            "/PackagePath:`"$primaryCabPath`"",
            '/NoRestart'
        ) -Description 'Stage 2/3: Installing NetFx3 CAB directly via DISM /Add-Package (offline)'

        $lastExitCode = $stage2a.ExitCode
        if ($stage2a.ExitCode -in @(0, 3010)) {
            if ($stage2a.ExitCode -eq 3010) { $rebootRequired = $true }
            Write-Log -Level 'OK' -Message ('NetFx3 CAB staged directly into CBS: ' + (Format-DismError $stage2a.ExitCode))

            # Ensure NetFx3 optional feature state is enabled
            $midFeature = Get-NetFx3FeatureState
            if ($midFeature.State -in @('Enabled', 'Enable Pending')) {
                $installSucceeded = $true
            } else {
                $stage2b = Invoke-Dism -Arguments @(
                    '/Online',
                    '/Enable-Feature',
                    '/FeatureName:NetFx3',
                    '/All',
                    "/Source:`"$sxsDir`"",
                    '/LimitAccess',
                    '/NoRestart'
                ) -Description 'Stage 2b/3: Activating staged NetFx3 feature offline'
                $lastExitCode = $stage2b.ExitCode
                if ($stage2b.ExitCode -in @(0, 3010)) {
                    $installSucceeded = $true
                    if ($stage2b.ExitCode -eq 3010) { $rebootRequired = $true }
                    Write-Log -Level 'OK' -Message ('Stage 2b succeeded: ' + (Format-DismError $stage2b.ExitCode))
                } else {
                    Write-Log -Level 'WARN' -Message ('Stage 2b failed: ' + (Format-DismError $stage2b.ExitCode))
                }
            }
        } else {
            Write-Log -Level 'WARN' -Message ('Stage 2 (/Add-Package) failed: ' + (Format-DismError $stage2a.ExitCode))
        }
    }

    # Stage 3: Offline FoD Capability installation using bundled FoDMetadata_Client.cab
    if (-not $installSucceeded) {
        $stage3 = Invoke-Dism -Arguments @(
            '/Online',
            '/Add-Capability',
            '/CapabilityName:NetFX3~~~~',
            "/Source:`"$sxsDir`"",
            '/LimitAccess',
            '/NoRestart'
        ) -Description 'Stage 3/3: Installing NetFX3~~~~ capability offline via DISM /Add-Capability (/LimitAccess)'

        $lastExitCode = $stage3.ExitCode
        if ($stage3.ExitCode -in @(0, 3010)) {
            $installSucceeded = $true
            if ($stage3.ExitCode -eq 3010) { $rebootRequired = $true }
            Write-Log -Level 'OK' -Message ('Stage 3 succeeded: ' + (Format-DismError $stage3.ExitCode))
        } else {
            Write-Log -Level 'ERROR' -Message ('Stage 3 failed: ' + (Format-DismError $stage3.ExitCode))
        }
    }

    if (-not $installSucceeded) {
        Write-Log -Level 'ERROR' -Message ('All offline installation stages failed. Last error: ' + (Format-DismError $lastExitCode))
        Write-Log -Level 'ERROR' -Message "Inspect detailed CBS/DISM logs at: $DismLogPath and C:\Windows\Logs\CBS\CBS.log"
        exit $lastExitCode
    }

    # Optional WCF Activation features if explicitly requested
    if ($EnableWcfActivation) {
        Write-Log -Level 'STEP' -Message 'Enabling optional WCF HTTP / Non-HTTP Activation features offline...'
        foreach ($wcfFeat in @('WCF-HTTP-Activation', 'WCF-NonHTTP-Activation')) {
            $wcfRes = Invoke-Dism -Arguments @(
                '/Online',
                '/Enable-Feature',
                "/FeatureName:$wcfFeat",
                '/All',
                "/Source:`"$sxsDir`"",
                '/LimitAccess',
                '/NoRestart'
            ) -Description "Enabling $wcfFeat offline"
            if ($wcfRes.ExitCode -eq 3010) {
                $rebootRequired = $true
                Write-Log -Level 'OK' -Message "$wcfFeat enabled (reboot required)."
            } elseif ($wcfRes.ExitCode -eq 0) {
                Write-Log -Level 'OK' -Message "$wcfFeat enabled."
            } else {
                Write-Log -Level 'WARN' -Message ("Optional feature $wcfFeat returned: " + (Format-DismError $wcfRes.ExitCode))
            }
        }
    }

    # 7. Post-Installation Verification
    Write-Log -Level 'STEP' -Message 'Verifying .NET Framework 3.5 installation...'
    $postFeature = Get-NetFx3FeatureState
    $postReg     = Get-NetFx35RegistryState
    $postFiles   = Test-NetFx35RuntimeFiles

    Write-Log -Level 'INFO' -Message ("DISM Feature State : {0}" -f $postFeature.State)
    Write-Log -Level 'INFO' -Message ("Registry NDP\v3.5  : Installed={0}, Version={1}, SP={2}" -f $postReg.Installed, $postReg.Version, $postReg.SP)
    Write-Log -Level 'INFO' -Message ("Core Runtime Files : AllPresent={0}" -f $postFiles.AllPresent)

    if ($postFeature.State -eq 'Enable Pending' -or $rebootRequired) {
        Write-Log -Level 'OK' -Message '.NET Framework 3.5 offline installation succeeded. A system restart is required to finalize activation (exit code 3010).'
        exit 3010
    }

    if ($postFeature.State -eq 'Enabled' -and $postReg.Installed -and $postFiles.AllPresent) {
        Write-Log -Level 'OK' -Message 'Microsoft .NET Framework 3.5 (including .NET 2.0 and 3.0) is installed, verified, and ready for use.'
        exit 0
    }

    if ($postFeature.State -eq 'Enabled' -or $postReg.Installed) {
        Write-Log -Level 'WARN' -Message 'NetFx3 reports enabled, but some post-install checks are pending. A reboot is recommended.'
        if (-not $postFiles.AllPresent) {
            Write-Log -Level 'WARN' -Message ('Missing runtime files prior to reboot: ' + ($postFiles.Missing -join ', '))
        }
        exit 3010
    }

    Write-Log -Level 'ERROR' -Message "Post-install verification did not confirm NetFx3 as enabled. Check $DismLogPath."
    exit 1
} catch {
    Write-Log -Level 'ERROR' -Message ("Unhandled error: {0}" -f $_.Exception.Message)
    Write-Log -Level 'ERROR' -Message ("Stack trace: {0}" -f $_.ScriptStackTrace)
    exit 1
} finally {
    if ($TempStagingDir -and (Test-Path -LiteralPath $TempStagingDir)) {
        Remove-Item -LiteralPath $TempStagingDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

