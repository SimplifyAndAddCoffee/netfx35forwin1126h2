<#
.SYNOPSIS
    PDQ Deploy PowerShell Step script for offline Microsoft .NET Framework 3.5
    installation on Windows 11 26H2 (10.0.26300.1 / Germanium 26100-26300 x64).

.DESCRIPTION
    Drop-in script for a PDQ Deploy "PowerShell" step (either pasted inline or
    referenced as a .ps1 file).

    Supports two deployment patterns:
      1. UNC / PDQ Repository Share (no attached files needed):
         Set $SourceDir below (e.g. '\\YourServer\PDQRepo\netfx35for26h2') or pass -SourceDir.
         All payloads are verified and staged locally into C:\Windows\Temp so
         TrustedInstaller (TiWorker.exe) never needs SMB share permissions.
      2. Attached Files in PDQ Deploy:
         Leave $SourceDir blank and attach the files from .\sxs\ (and optionally
         Install-NetFx35.ps1) in the PDQ step's "Files" field.

    Configure PDQ Deploy Success Codes: 0,3010
#>

[CmdletBinding()]
param(
    # >>> SET THIS TO YOUR UNC/REPO PATH IF NOT ATTACHING FILES TO THE PDQ STEP <<<
    [string]$SourceDir = '',
    [switch]$EnableWcfActivation,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$PrimaryCabName = 'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab'
$ExpectedParts = [ordered]@{
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part01' = @{ Size = 20000000; Sha256 = 'F7B4A73C75509FEF01B817EF01C2E111AE6B50C3644A405156FB03ECE2764C6D' }
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part02' = @{ Size = 20000000; Sha256 = 'D53FD924F9830972D50BDB32061E733A2FEE47770863873D1B354CA0F8107C16' }
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part03' = @{ Size = 20000000; Sha256 = '634E994F347EE475BEFAADB8D9CF1E999EA60FC49198C793F21EC4F4617AB4D3' }
    'Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part04' = @{ Size = 11321276; Sha256 = 'AD421CEE51F2D2DA306D818324FC9A2B8A9DC7E4B951761A19CDC6D14AF42BC8' }
}
$ExpectedCabSize   = 71321276
$ExpectedCabSha256 = 'DC3AF93AF5C64DC115409437D31018BAF2C3C46167806A599124BC905AE512F6'
$MetadataCabs = @(
    'FoDMetadata_Client.cab',
    'Microsoft-Windows-FodMetadataServicing-Desktop-CompDB-Package.cab',
    'Microsoft-Windows-FodMetadataServicing-Desktop-Metadata-Package.cab'
)

function Write-PdqLog {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    try { [Console]::WriteLine($line) } catch { Write-Output $line }
}

# Build candidate search roots
$roots = @()
if (-not [string]::IsNullOrWhiteSpace($SourceDir))         { $roots += $SourceDir.Trim().Trim('"').TrimEnd('\') }
if (-not [string]::IsNullOrWhiteSpace($env:NETFX35_SOURCE)) { $roots += $env:NETFX35_SOURCE.Trim().Trim('"').TrimEnd('\') }
if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $roots += $PSScriptRoot.TrimEnd('\')
    $parent = Split-Path -Path $PSScriptRoot -Parent
    if ($parent) { $roots += $parent.TrimEnd('\') }
}
$cwd = (Get-Location).Path.TrimEnd('\')
if (-not [string]::IsNullOrWhiteSpace($cwd)) { $roots += $cwd }

# 1. If full Install-NetFx35.ps1 is accessible alongside payloads, delegate to it directly
$foundPs1 = $null
$foundPayloadDir = $null
$firstPart = ($ExpectedParts.Keys | Select-Object -First 1)

foreach ($r in ($roots | Select-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $r -PathType Container)) { continue }
    if (-not $foundPs1 -and (Test-Path -LiteralPath (Join-Path $r 'Install-NetFx35.ps1') -PathType Leaf)) {
        $foundPs1 = Join-Path $r 'Install-NetFx35.ps1'
    }
    if (-not $foundPayloadDir) {
        foreach ($sub in @((Join-Path $r 'sxs'), $r)) {
            if ((Test-Path -LiteralPath (Join-Path $sub $PrimaryCabName) -PathType Leaf) -or
                (Test-Path -LiteralPath (Join-Path $sub $firstPart) -PathType Leaf)) {
                $foundPayloadDir = $sub.TrimEnd('\')
                break
            }
        }
    }
}

if ($foundPs1 -and $foundPayloadDir) {
    Write-PdqLog "Delegating to $foundPs1 (SourceDir: $foundPayloadDir)"
    $params = @{
        NonInteractive = $true
        NoRestart      = $true
        SourceDir      = $foundPayloadDir
    }
    if ($EnableWcfActivation) { $params['EnableWcfActivation'] = $true }
    if ($Force)               { $params['Force'] = $true }
    & $foundPs1 @params
    exit $LASTEXITCODE
}

if (-not $foundPayloadDir) {
    Write-PdqLog '[ERROR] Could not locate .NET 3.5 offline payloads (.cab or .cab.part01).'
    Write-PdqLog ('Searched roots: ' + (($roots | Select-Object -Unique) -join '; '))
    Write-PdqLog 'Fix: Set $SourceDir at the top of this script (e.g. \\YourServer\PDQRepo\netfx35for26h2) or attach sxs\* files to the PDQ step.'
    exit 2
}

# 2. Standalone inline execution (works even if pasted directly into PDQ PowerShell Step with only sxs\* attached)
Write-PdqLog "Running standalone PDQ offline installer using payload source: $foundPayloadDir"

if (-not [Environment]::Is64BitOperatingSystem) {
    Write-PdqLog '[ERROR] 64-bit Windows 11 (amd64) is required.'
    exit 216
}

$dismExe = if (-not [Environment]::Is64BitProcess -and (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'Sysnative\dism.exe'))) {
    Join-Path $env:SystemRoot 'Sysnative\dism.exe'
} else {
    Join-Path $env:SystemRoot 'System32\dism.exe'
}

# Fast check: already installed?
$regKey = 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v3.5'
if ((Test-Path -LiteralPath $regKey) -and ([int](Get-ItemProperty -LiteralPath $regKey).Install -eq 1) -and
    (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v3.5\csc.exe'))) {
    Write-PdqLog '[OK] .NET Framework 3.5 is already installed.'
    exit 0
}

$stageDir = Join-Path (Join-Path $env:SystemRoot 'Temp') ("NetFx35-26H2-PDQ_{0}" -f ([Guid]::NewGuid().ToString('N')))
$dismLog  = Join-Path (Join-Path $env:SystemRoot 'Temp') ("NetFx35-26H2-PDQ_{0}.dism.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

try {
    foreach ($meta in $MetadataCabs) {
        $srcMeta = Join-Path $foundPayloadDir $meta
        if (Test-Path -LiteralPath $srcMeta -PathType Leaf) {
            Copy-Item -LiteralPath $srcMeta -Destination (Join-Path $stageDir $meta) -Force
        }
    }

    $stagedCab = Join-Path $stageDir $PrimaryCabName
    $directCab = Join-Path $foundPayloadDir $PrimaryCabName
    if (Test-Path -LiteralPath $directCab -PathType Leaf) {
        Copy-Item -LiteralPath $directCab -Destination $stagedCab -Force
    } else {
        Write-PdqLog 'Verifying and reassembling split CAB parts (.part01-.part04)...'
        $outStream = [System.IO.File]::Create($stagedCab)
        try {
            foreach ($partName in $ExpectedParts.Keys) {
                $spec = $ExpectedParts[$partName]
                $partPath = Join-Path $foundPayloadDir $partName
                if (-not (Test-Path -LiteralPath $partPath -PathType Leaf)) {
                    throw "Missing split payload part: $partPath"
                }
                $h = (Get-FileHash -LiteralPath $partPath -Algorithm SHA256).Hash.ToUpperInvariant()
                if ($h -ne $spec.Sha256) {
                    throw "SHA-256 mismatch on $partName (expected $($spec.Sha256), got $h)"
                }
                $inStream = [System.IO.File]::OpenRead($partPath)
                try { $inStream.CopyTo($outStream) } finally { $inStream.Dispose() }
            }
        } finally {
            $outStream.Dispose()
        }
    }

    $cabInfo = Get-Item -LiteralPath $stagedCab
    $cabHash = (Get-FileHash -LiteralPath $stagedCab -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($cabInfo.Length -ne $ExpectedCabSize -or $cabHash -ne $ExpectedCabSha256) {
        throw "Reassembled CAB verification failed (size=$($cabInfo.Length), sha256=$cabHash)"
    }
    Write-PdqLog "[OK] Verified $PrimaryCabName ($($cabInfo.Length) bytes, SHA-256 OK)"

    # Stage 1: Enable-Feature /LimitAccess
    Write-PdqLog 'Stage 1/3: DISM /Enable-Feature /FeatureName:NetFx3 /LimitAccess'
    & $dismExe /Online /Enable-Feature /FeatureName:NetFx3 /All "/Source:$stageDir" /LimitAccess /NoRestart "/LogPath:$dismLog"
    $rc = $LASTEXITCODE

    # Stage 2: Direct /Add-Package fallback
    if ($rc -notin @(0, 3010)) {
        Write-PdqLog "Stage 1 exited $rc. Stage 2/3: DISM /Add-Package"
        & $dismExe /Online /Add-Package "/PackagePath:$stagedCab" /NoRestart "/LogPath:$dismLog"
        $rc = $LASTEXITCODE
        if ($rc -in @(0, 3010)) {
            & $dismExe /Online /Enable-Feature /FeatureName:NetFx3 /All "/Source:$stageDir" /LimitAccess /NoRestart "/LogPath:$dismLog"
            if ($LASTEXITCODE -eq 3010) { $rc = 3010 } elseif ($LASTEXITCODE -ne 0) { $rc = $LASTEXITCODE }
        }
    }

    # Stage 3: /Add-Capability fallback
    if ($rc -notin @(0, 3010)) {
        Write-PdqLog "Stage 2 exited $rc. Stage 3/3: DISM /Add-Capability"
        & $dismExe /Online /Add-Capability /CapabilityName:NetFX3~~~~ "/Source:$stageDir" /LimitAccess /NoRestart "/LogPath:$dismLog"
        $rc = $LASTEXITCODE
    }

    if ($rc -in @(0, 3010) -and $EnableWcfActivation) {
        foreach ($feat in @('WCF-HTTP-Activation', 'WCF-NonHTTP-Activation')) {
            & $dismExe /Online /Enable-Feature "/FeatureName:$feat" /All "/Source:$stageDir" /LimitAccess /NoRestart "/LogPath:$dismLog"
            if ($LASTEXITCODE -eq 3010) { $rc = 3010 }
        }
    }

    Write-PdqLog "Completed with exit code $rc (DISM log: $dismLog)"
    exit $rc
} finally {
    if (Test-Path -LiteralPath $stageDir) {
        Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
