# Microsoft .NET Framework 3.5 Offline Standalone Installer for Windows 11 26H2 (`10.0.26300.1`)

Self-contained, completely offline installer for **Microsoft .NET Framework 3.5 (includes .NET 2.0 and 3.0)** on **Windows 11, version 26H2 (Build `10.0.26300.1` and `26300.x`, x64/amd64)**.

It bundles all official Microsoft-signed Feature on Demand (FoD) payloads and metadata CABs in `sxs\` and never connects to Windows Update, WSUS, or any external servicing channel server.

---

## Why This Package Exists

1. **Windows 11 26H2 (`10.0.26300`) vs. Windows 11 26H1 (`28000`)**:
   - Windows 11 26H1 (Build `28000+`, Bromine) removed `.NET Framework 3.5` as a Windows Optional Feature and uses a standalone `.exe` installer that rejects Build `26300` with `0x81F40001`.
   - Windows 11 26H2 (Build `10.0.26300.1` / `26300.x`) runs on the **Germanium** platform baseline shared with 24H2 (`26100`) and 25H2 (`26200`) and still installs `.NET Framework 3.5` as the `NetFx3` Windows Feature on Demand.
2. **Servicing Channel Gaps**:
   - On `10.0.26300.1` (and air-gapped or WSUS-managed environments), Windows Update servicing channels fail to serve `NetFx3` on demand (`0x800f081f` / `0x800f0950` / `0x800f0954`).
3. **Cryptographically Verified Payload**:
   - Inspected directly against Windows 11 26H2's own signed `Microsoft-Windows-FoDMetadata-Package.cab` (`DesktopTargetCompDB_FOD_Neutral.xml` and `NetFX3~.mum`), which specifies:
     - Package: `Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab` (`10.0.26100.1`)
     - Size: `71,321,276` bytes
     - SHA-256 (hex): `dc3af93af5c64dc115409437d31018baf2c3c46167806a599124bc905ae512f6`
     - SHA-256 (base64): `3Dr5OvXGTcEVQJQ30xAYuvLDxGFngGpZkSS8kFrlEvY=`
   - Extracted directly from Microsoft's official `26100.1.240331-1435.ge_release_amd64fre_CLIENT_LOF_PACKAGES_OEM.iso` alongside the matching `FoDMetadata_Client.cab` and desktop servicing metadata CABs.

---

## Contents

All files are strictly under **20 MB** (below GitHub's 25 MB web upload limit). At runtime, `Install-NetFx35.ps1` verifies every `.part01`–`.part04` SHA-256 hash, reassembles the full Microsoft-signed CAB in `%TEMP%`, verifies the reassembled CAB's SHA-256 and Authenticode signature, runs DISM offline, and cleans up the temporary folder automatically.

```text
netfx35for26h2/
├── Install-NetFx35.bat                  # Interactive / CLI / PDQ Install Step bootstrapper
├── Install-NetFx35.ps1                  # Offline verification, part reassembly & 3-stage DISM engine
├── SHA256SUMS.txt                       # SHA-256 checksums for all bundled payload parts & metadata CABs
├── README.md                            # This file
├── pdq/
│   ├── PDQ-CommandStep.bat              # Turnkey PDQ Deploy Command Step script (UNC or attached files)
│   ├── PDQ-PowerShellStep.ps1           # Turnkey PDQ Deploy PowerShell Step script (UNC or attached files)
│   └── README-PDQ.md                    # Step-by-step PDQ Deploy setup guide
└── sxs/
    ├── Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part01  (20.0 MB)
    ├── Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part02  (20.0 MB)
    ├── Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part03  (20.0 MB)
    ├── Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part04  (11.3 MB)
    ├── FoDMetadata_Client.cab                                                         (511 KB)
    ├── Microsoft-Windows-FodMetadataServicing-Desktop-CompDB-Package.cab              (190 KB)
    └── Microsoft-Windows-FodMetadataServicing-Desktop-Metadata-Package.cab            (461 KB)
```

*(If you ever want the single reassembled `.cab` manually, run `copy /b sxs\Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part* sxs\Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab` on Windows or `cat sxs/*.cab.part* > sxs/Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab` on Linux/macOS — the installer also detects and uses the single `.cab` directly if present.)*

---

## Usage

Copy the entire `netfx35for26h2` folder to the target Windows 11 26H2 x64 machine (local disk, USB drive, or UNC share). No internet connection is required.

### Interactive (Double-Click)
Double-click **`Install-NetFx35.bat`**. It will:
1. Request Administrator elevation via UAC (if not already elevated).
2. Verify OS architecture, build compatibility, and SHA-256 / Authenticode integrity of all CABs in `sxs\`.
3. Install `.NET Framework 3.5` completely offline (zero network access).
4. Verify the Windows feature state, registry (`HKLM\SOFTWARE\Microsoft\NET Framework Setup\NDP\v3.5`), and core 32-bit/64-bit runtime binaries.

### PDQ Deploy (Install, Command, or PowerShell Step)
See [`pdq/README-PDQ.md`](pdq/README-PDQ.md) for full configuration details:
- **Install Step (Recommended)**: Point **Install File** to `Install-NetFx35.bat`, **check "Include Entire Directory"**, and set **Success Codes** to `0,3010`. PDQ unattended mode (no pause, no UAC, full console output) is auto-detected.
- **Command Step**: Use `pdq\PDQ-CommandStep.bat` or call `Install-NetFx35.bat /pdq /norestart /source:"\\YourServer\PDQRepo\netfx35for26h2"`.
- **PowerShell Step**: Use `pdq\PDQ-PowerShellStep.ps1` with `$SourceDir` configured or `sxs\*` attached.

### Command Line / Unattended Deployment

```cmd
:: Silent installation (run from an elevated prompt / deployment tool)
Install-NetFx35.bat /quiet /norestart

:: Unattended PDQ/deployment run with full console output and explicit UNC source
Install-NetFx35.bat /pdq /norestart /source:"\\YourServer\PDQRepo\netfx35for26h2"

:: Verify payload integrity and current NetFx3 status without making changes
Install-NetFx35.bat /verify

:: Also enable WCF HTTP and Non-HTTP Activation offline
Install-NetFx35.bat /wcf

:: Direct PowerShell invocation
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-NetFx35.ps1 -NonInteractive -NoRestart
```

### Supported Switches

| Batch Switch | PowerShell Parameter | Description |
| :--- | :--- | :--- |
| `/q`, `/quiet` | `-Quiet` | Silent unattended mode (errors only; requires pre-elevated shell; no pauses or UAC) |
| `/pdq`, `/unattended` | `-NonInteractive` | Unattended mode with full stdout progress (auto-detected under PDQ Deploy / Session 0) |
| `/source:"<path>"` | `-SourceDir "<path>"` | Explicit path to package root or `sxs` folder (local or UNC; also honors `NETFX35_SOURCE`) |
| `/norestart` | `-NoRestart` | Never reboot automatically (returns exit code `3010` if a restart is needed) |
| `/verify` | `-VerifyOnly` | Validate OS, SHA-256 hashes, Authenticode signature, and current `.NET 3.5` state only |
| `/wcf` | `-EnableWcfActivation` | Also enable `WCF-HTTP-Activation` and `WCF-NonHTTP-Activation` offline |
| `/force` | `-Force` | Bypass OS build range check (`26100`–`26399` are accepted automatically) |
| `/?`, `/help` | `Get-Help .\Install-NetFx35.ps1` | Display usage information |

---

## Offline Installation Pipeline

To ensure reliability across clean installs, air-gapped systems, and WSUS-managed environments, `Install-NetFx35.ps1` executes up to three strictly offline DISM stages (stopping at the first that succeeds):

1. **Stage 1 — `DISM /Enable-Feature /LimitAccess`**:
   `dism.exe /Online /Enable-Feature /FeatureName:NetFx3 /All /Source:"<dir>\sxs" /LimitAccess /NoRestart`
2. **Stage 2 — Direct CBS Package Staging (`DISM /Add-Package`)**:
   If Stage 1 fails (for example due to WSUS/servicing lookup quirks), directly injects `Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab` into CBS via `dism.exe /Online /Add-Package /PackagePath:"..." /NoRestart`, then activates `NetFx3` if not already enabled.
3. **Stage 3 — Offline Capability (`DISM /Add-Capability /LimitAccess`)**:
   Uses the bundled `FoDMetadata_Client.cab` with `dism.exe /Online /Add-Capability /CapabilityName:NetFX3~~~~ /Source:"<dir>\sxs" /LimitAccess /NoRestart`.

---

## Exit Codes & Logs

- **`0`**: `.NET Framework 3.5` installed and verified; no reboot required.
- **`3010`**: Installation succeeded; a restart is required to complete activation.
- **Non-zero**: Error occurred; inspect logs saved automatically to:
  - `%TEMP%\NetFx35-26H2-Install_<timestamp>.log`
  - `%TEMP%\NetFx35-26H2-Install_<timestamp>.dism.log`
