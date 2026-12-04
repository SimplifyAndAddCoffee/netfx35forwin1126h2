@echo off
setlocal EnableExtensions

:: ============================================================================
:: PDQ Deploy - Command Step Script for Offline .NET Framework 3.5 (Win11 26H2)
:: ============================================================================
:: USAGE IN PDQ DEPLOY (Command Step):
::   Option A (UNC / PDQ Repository - no attached files needed):
::     Set SOURCE_DIR below to your network share or PDQ Repository path, e.g.:
::       set "SOURCE_DIR=\\YourServer\PDQRepo\netfx35for26h2"
::     (Ensure "Run As" uses a Deploy User with read access to the share; the
::      script copies/reassembles payloads into C:\Windows\Temp locally so
::      TrustedInstaller / DISM never needs SMB share permissions.)
::
::   Option B (Attached Files on the Command Step):
::     Leave SOURCE_DIR blank and attach all files from sxs\ (and optionally
::     Install-NetFx35.ps1) in the step's "Files" field.
::
::   Success Codes in PDQ Deploy: 0,3010
:: ============================================================================

:: >>> CONFIGURE THIS PATH FOR OPTION A (leave blank if attaching files) <<<
set "SOURCE_DIR="

if not "%~1"=="" set "SOURCE_DIR=%~1"
if defined NETFX35_SOURCE if not defined SOURCE_DIR set "SOURCE_DIR=%NETFX35_SOURCE%"
if not defined SOURCE_DIR goto :source_norm_done
set "SOURCE_DIR=%SOURCE_DIR:"=%"
if not defined SOURCE_DIR goto :source_norm_done
if "%SOURCE_DIR:~-1%"=="\" set "SOURCE_DIR=%SOURCE_DIR:~0,-1%"
:source_norm_done

set "PRIMARY_CAB=Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab"
set "PRIMARY_PART1=%PRIMARY_CAB%.part01"

:: Resolve native 64-bit PowerShell and DISM
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
set "DISM_EXE=%SystemRoot%\System32\dism.exe"
if defined PROCESSOR_ARCHITEW6432 (
    if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" (
        set "PS_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    )
    if exist "%SystemRoot%\Sysnative\dism.exe" (
        set "DISM_EXE=%SystemRoot%\Sysnative\dism.exe"
    )
)

set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "CALLER_DIR=%CD%"

set "FOUND_PS1="
set "FOUND_PAYLOAD_DIR="

if defined SOURCE_DIR call :probe "%SOURCE_DIR%"
call :probe "%CALLER_DIR%"
if /i not "%SCRIPT_DIR%"=="%CALLER_DIR%" call :probe "%SCRIPT_DIR%"

:: Prefer full Install-NetFx35.ps1 (includes SHA-256 + Authenticode + OS checks)
if defined FOUND_PS1 if defined FOUND_PAYLOAD_DIR goto :run_ps1

:: Zero-dependency fallback if only payload CAB/parts were attached or pointed to
if defined FOUND_PAYLOAD_DIR goto :run_dism_fallback

echo [ERROR] No .NET 3.5 offline source files found!
echo         Current PDQ exec folder: "%CALLER_DIR%"
if defined SOURCE_DIR (
    echo         Configured SOURCE_DIR  : "%SOURCE_DIR%"
) else (
    echo         Configured SOURCE_DIR  : ^(not set^)
)
echo         Fix: Set SOURCE_DIR at the top of this Command Step to your network share
echo              ^(e.g. \\YourServer\PDQRepo\netfx35for26h2^), OR use an Install Step
echo              pointing to Install-NetFx35.bat with "Include Entire Directory" checked.
exit /b 2

:run_ps1
echo [PDQ] Running Install-NetFx35.ps1 from "%FOUND_PS1%"
echo [PDQ] Payload source: "%FOUND_PAYLOAD_DIR%"
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%FOUND_PS1%" -NonInteractive -NoRestart -SourceDir "%FOUND_PAYLOAD_DIR%"
exit /b %errorlevel%

:run_dism_fallback
echo [PDQ] Install-NetFx35.ps1 not present; running built-in offline DISM installer.
echo [PDQ] Payload source: "%FOUND_PAYLOAD_DIR%"

set "STAGE_DIR=%SystemRoot%\Temp\NetFx35-26H2-PDQ_%RANDOM%_%RANDOM%"
set "DISM_LOG=%SystemRoot%\Temp\NetFx35-26H2-PDQ_%RANDOM%.dism.log"
mkdir "%STAGE_DIR%" >nul 2>&1

for %%M in (
    "FoDMetadata_Client.cab"
    "Microsoft-Windows-FodMetadataServicing-Desktop-CompDB-Package.cab"
    "Microsoft-Windows-FodMetadataServicing-Desktop-Metadata-Package.cab"
) do (
    if exist "%FOUND_PAYLOAD_DIR%\%%~M" copy /y "%FOUND_PAYLOAD_DIR%\%%~M" "%STAGE_DIR%\%%~M" >nul
)

if exist "%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%" (
    copy /y "%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%" "%STAGE_DIR%\%PRIMARY_CAB%" >nul
    if errorlevel 1 goto :stage_fail
) else (
    for %%N in (01 02 03 04) do (
        if not exist "%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%.part%%N" (
            echo [ERROR] Missing split part: "%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%.part%%N"
            goto :stage_fail
        )
    )
    echo [PDQ] Reassembling .part01-.part04 into "%STAGE_DIR%\%PRIMARY_CAB%"...
    copy /b "%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%.part01"+"%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%.part02"+"%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%.part03"+"%FOUND_PAYLOAD_DIR%\%PRIMARY_CAB%.part04" "%STAGE_DIR%\%PRIMARY_CAB%" >nul
    if errorlevel 1 goto :stage_fail
)

echo [PDQ] Stage 1/3: DISM /Enable-Feature /FeatureName:NetFx3 /LimitAccess
"%DISM_EXE%" /Online /Enable-Feature /FeatureName:NetFx3 /All /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
set "RC=%errorlevel%"
if "%RC%"=="0" goto :cleanup
if "%RC%"=="3010" goto :cleanup

echo [PDQ] Stage 1 returned %RC%. Stage 2/3: DISM /Add-Package
"%DISM_EXE%" /Online /Add-Package /PackagePath:"%STAGE_DIR%\%PRIMARY_CAB%" /NoRestart /LogPath:"%DISM_LOG%"
set "RC=%errorlevel%"
if "%RC%"=="0" goto :stage2b
if "%RC%"=="3010" goto :stage2b

echo [PDQ] Stage 2 returned %RC%. Stage 3/3: DISM /Add-Capability
"%DISM_EXE%" /Online /Add-Capability /CapabilityName:NetFX3~~~~ /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
set "RC=%errorlevel%"
goto :cleanup

:stage2b
"%DISM_EXE%" /Online /Enable-Feature /FeatureName:NetFx3 /All /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
set "RC2=%errorlevel%"
if "%RC2%"=="3010" set "RC=3010"
if not "%RC2%"=="0" if not "%RC2%"=="3010" set "RC=%RC2%"

:cleanup
rd /s /q "%STAGE_DIR%" >nul 2>&1
echo [PDQ] Finished with exit code %RC% ^(DISM log: "%DISM_LOG%"^).
exit /b %RC%

:stage_fail
rd /s /q "%STAGE_DIR%" >nul 2>&1
echo [ERROR] Failed to stage offline payloads to "%STAGE_DIR%".
exit /b 13

:probe
set "P=%~1"
if "%P%"=="" goto :eof
if "%P:~-1%"=="\" set "P=%P:~0,-1%"
if not defined FOUND_PS1 if exist "%P%\Install-NetFx35.ps1" set "FOUND_PS1=%P%\Install-NetFx35.ps1"
if not defined FOUND_PS1 if exist "%P%\..\Install-NetFx35.ps1" (
    for %%F in ("%P%\..\Install-NetFx35.ps1") do set "FOUND_PS1=%%~fF"
)
if not defined FOUND_PAYLOAD_DIR if exist "%P%\sxs\%PRIMARY_CAB%"   set "FOUND_PAYLOAD_DIR=%P%\sxs"
if not defined FOUND_PAYLOAD_DIR if exist "%P%\sxs\%PRIMARY_PART1%" set "FOUND_PAYLOAD_DIR=%P%\sxs"
if not defined FOUND_PAYLOAD_DIR if exist "%P%\%PRIMARY_CAB%"       set "FOUND_PAYLOAD_DIR=%P%"
if not defined FOUND_PAYLOAD_DIR if exist "%P%\%PRIMARY_PART1%"     set "FOUND_PAYLOAD_DIR=%P%"
goto :eof
