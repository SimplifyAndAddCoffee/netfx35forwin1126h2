@echo off
setlocal EnableExtensions

:: ============================================================================
:: Offline Standalone Installer for Microsoft .NET Framework 3.5
:: Target OS: Windows 11 26H2 (Build 10.0.26300.1 / Germanium 26100-26300 x64)
:: Compatible with interactive runs, CLI, and PDQ Deploy (Install/Command Step)
:: Uses bundled Microsoft-signed offline CAB payloads (zero WU/WSUS access)
:: ============================================================================

set "QUIET=0"
set "NONINTERACTIVE=0"
set "IS_PDQ=0"
set "VERIFY=0"
set "WCF=0"
set "PS_ARGS="
set "SOURCE_DIR="
if defined NETFX35_SOURCE set "SOURCE_DIR=%NETFX35_SOURCE%"

set "PRIMARY_CAB=Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab"
set "PRIMARY_PART1=%PRIMARY_CAB%.part01"

:: Auto-detect PDQ Deploy Runner and Session 0 / non-interactive service contexts
set "ENV_PROBE=%~dp0;%CD%"
if /i not "%ENV_PROBE:PDQDeployRunner=%"=="%ENV_PROBE%" set "IS_PDQ=1"
if /i not "%ENV_PROBE:AdminArsenal=%"=="%ENV_PROBE%" set "IS_PDQ=1"
if "%IS_PDQ%"=="1" set "NONINTERACTIVE=1"
if not defined SESSIONNAME set "NONINTERACTIVE=1"
if defined SESSIONNAME if /i "%SESSIONNAME%"=="Services" set "NONINTERACTIVE=1"
if not defined USERNAME goto :after_user_check
if "%USERNAME:~-1%"=="$" set "NONINTERACTIVE=1"
:after_user_check

:: Preserve caller working directory and script directory (without trailing slash)
set "CALLER_DIR=%CD%"
set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"

:parse_args
if "%~1"=="" goto :args_done
set "ARG=%~1"
set "ARG=%ARG:"=%"
if "%ARG%"=="" (
    shift
    goto :parse_args
)
if /i "%ARG%"=="/q"           goto :arg_quiet
if /i "%ARG%"=="/quiet"       goto :arg_quiet
if /i "%ARG%"=="-q"           goto :arg_quiet
if /i "%ARG%"=="-quiet"       goto :arg_quiet
if /i "%ARG%"=="/pdq"         goto :arg_noninteractive
if /i "%ARG%"=="/unattended"  goto :arg_noninteractive
if /i "%ARG%"=="/nopause"     goto :arg_noninteractive
if /i "%ARG%"=="-noninteractive" goto :arg_noninteractive
if /i "%ARG%"=="/norestart"   goto :arg_norestart
if /i "%ARG%"=="-norestart"   goto :arg_norestart
if /i "%ARG%"=="/verify"      goto :arg_verify
if /i "%ARG%"=="-verify"      goto :arg_verify
if /i "%ARG%"=="-verifyonly"  goto :arg_verify
if /i "%ARG%"=="/force"       goto :arg_force
if /i "%ARG%"=="-force"       goto :arg_force
if /i "%ARG%"=="/wcf"         goto :arg_wcf
if /i "%ARG%"=="-wcf"         goto :arg_wcf
if /i "%ARG%"=="/source"      goto :arg_source_next
if /i "%ARG%"=="-source"      goto :arg_source_next
if /i "%ARG%"=="-sourcedir"   goto :arg_source_next
if /i "%ARG:~0,8%"=="/source:" goto :arg_source_inline
if /i "%ARG:~0,8%"=="-source:" goto :arg_source_inline
if /i "%ARG%"=="/?"           goto :show_help
if /i "%ARG%"=="/h"           goto :show_help
if /i "%ARG%"=="/help"        goto :show_help
if /i "%ARG%"=="-h"           goto :show_help
if /i "%ARG%"=="--help"       goto :show_help

echo [ERROR] Unknown option: %~1
echo Run "%~nx0 /?" for usage.
exit /b 87

:arg_quiet
set "QUIET=1"
set "NONINTERACTIVE=1"
set "PS_ARGS=%PS_ARGS% -Quiet"
shift
goto :parse_args

:arg_noninteractive
set "NONINTERACTIVE=1"
set "PS_ARGS=%PS_ARGS% -NonInteractive"
shift
goto :parse_args

:arg_norestart
set "PS_ARGS=%PS_ARGS% -NoRestart"
shift
goto :parse_args

:arg_verify
set "VERIFY=1"
set "PS_ARGS=%PS_ARGS% -VerifyOnly"
shift
goto :parse_args

:arg_force
set "PS_ARGS=%PS_ARGS% -Force"
shift
goto :parse_args

:arg_wcf
set "WCF=1"
set "PS_ARGS=%PS_ARGS% -EnableWcfActivation"
shift
goto :parse_args

:arg_source_next
if "%~2"=="" (
    echo [ERROR] /source requires a directory path argument.
    exit /b 87
)
set "SOURCE_DIR=%~2"
shift
shift
goto :parse_args

:arg_source_inline
set "SOURCE_DIR=%ARG:~8%"
shift
goto :parse_args

:show_help
echo.
echo Microsoft .NET Framework 3.5 Offline Standalone Installer ^(Windows 11 26H2 / 10.0.26300^)
echo.
echo Usage: %~nx0 [options]
echo.
echo Options:
echo   /q, /quiet           Silent unattended install ^(errors only, no pause/UAC^)
echo   /pdq, /unattended    Unattended install with full console logging ^(auto-enabled in PDQ^)
echo   /norestart           Do not restart automatically ^(returns 3010 if reboot needed^)
echo   /source:"PATH"       Path to package root or sxs folder ^(local or UNC share^)
echo   /verify              Verify OS compatibility, SHA-256 hashes, and NetFx3 status only
echo   /wcf                 Also enable WCF-HTTP-Activation and WCF-NonHTTP-Activation offline
echo   /force               Override OS build range check
echo   /?, /help            Show this help message
echo.
echo PDQ Deploy Notes:
echo   - Install Step: Select Install-NetFx35.bat and CHECK "Include Entire Directory".
echo   - Command Step: Pass /source:"\\YourServer\Share\netfx35for26h2" or use pdq\PDQ-CommandStep.bat.
echo   - Success Codes: 0,3010
echo.
exit /b 0

:args_done
if not defined SOURCE_DIR goto :source_norm_done
set "SOURCE_DIR=%SOURCE_DIR:"=%"
if not defined SOURCE_DIR goto :source_norm_done
if "%SOURCE_DIR:~-1%"=="\" set "SOURCE_DIR=%SOURCE_DIR:~0,-1%"
:source_norm_done

if "%NONINTERACTIVE%"=="1" set "PS_ARGS=%PS_ARGS% -NonInteractive"

:: Resolve native 64-bit PowerShell and DISM even when launched from 32-bit WOW64 hosts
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

:: Check Administrator privileges unless running in /verify mode
if "%VERIFY%"=="1" goto :skip_admin_check
net session >nul 2>&1
if not errorlevel 1 goto :skip_admin_check
if "%NONINTERACTIVE%"=="1" (
    echo [ERROR] Administrator privileges are required in PDQ/unattended mode.
    echo         Configure the PDQ step to run as Local System or an Administrator Deploy User.
    exit /b 5
)
echo Requesting Administrator privileges via UAC...
set "BAT_SELF=%~f0"
set "BAT_ARGS=%*"
"%PS_EXE%" -NoLogo -NoProfile -Command "try { $a = '/c \"\"' + $env:BAT_SELF + '\" ' + $env:BAT_ARGS + '\"'; $p = Start-Process -FilePath $env:ComSpec -ArgumentList $a -Verb RunAs -Wait -PassThru; exit $p.ExitCode } catch { exit 1223 }"
exit /b %errorlevel%

:skip_admin_check

:: ============================================================================
:: Locate Install-NetFx35.ps1 and offline sxs payloads across candidate folders
:: Priority: /source (or NETFX35_SOURCE) -> script dir (%~dp0) -> caller dir (%CD%)
:: Checks both <dir>\sxs\ and flat <dir>\ (handles flattened PDQ Attached Files)
:: ============================================================================
set "FOUND_PS1="
set "FOUND_PAYLOAD_DIR="

if defined SOURCE_DIR call :probe_root "%SOURCE_DIR%"
call :probe_root "%SCRIPT_DIR%"
if /i not "%CALLER_DIR%"=="%SCRIPT_DIR%" call :probe_root "%CALLER_DIR%"

if "%IS_PDQ%"=="1" (
    echo [INFO] PDQ Deploy environment detected ^(unattended mode enabled, interactive pause disabled^).
)

:: Primary path: delegate to Install-NetFx35.ps1 when both PS1 and payloads are found
if defined FOUND_PS1 if defined FOUND_PAYLOAD_DIR goto :run_ps1

:: Fallback path: payloads exist (e.g. attached flat or via /source:\sxs) without Install-NetFx35.ps1
if defined FOUND_PAYLOAD_DIR goto :run_batch_fallback

:: Nothing found: print clear PDQ Deploy diagnostic and exit cleanly (never hang)
goto :missing_files

:run_ps1
echo [INFO] Launching PowerShell installer: "%FOUND_PS1%"
echo [INFO] Offline payload source        : "%FOUND_PAYLOAD_DIR%"
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%FOUND_PS1%" -SourceDir "%FOUND_PAYLOAD_DIR%" %PS_ARGS%
set "EXIT_CODE=%errorlevel%"
goto :finish

:run_batch_fallback
echo [WARN] Install-NetFx35.ps1 was not found, but offline NetFx3 payloads WERE found in:
echo        "%FOUND_PAYLOAD_DIR%"
echo [INFO] Falling back to built-in zero-dependency batch offline DISM installer...
call :batch_offline_install "%FOUND_PAYLOAD_DIR%"
set "EXIT_CODE=%errorlevel%"
goto :finish

:missing_files
echo.
echo [ERROR] Could not locate Install-NetFx35.ps1 or offline NetFx3 payloads ^(.cab / .cab.part01^).
echo.
echo Searched locations:
if defined SOURCE_DIR echo   - "%SOURCE_DIR%" and "%SOURCE_DIR%\sxs"
echo   - "%SCRIPT_DIR%" and "%SCRIPT_DIR%\sxs"
if /i not "%CALLER_DIR%"=="%SCRIPT_DIR%" echo   - "%CALLER_DIR%" and "%CALLER_DIR%\sxs"
echo.
echo Files currently present in "%SCRIPT_DIR%":
dir /b "%SCRIPT_DIR%" 2>nul
echo.
echo HOW TO FIX IN PDQ DEPLOY:
echo   1. Install Step ^(Recommended^):
echo      - Set Install File to: \\YourServer\Share\netfx35for26h2\Install-NetFx35.bat
echo      - CHECK the box: "Include Entire Directory" ^(copies Install-NetFx35.ps1 and sxs\^)
echo      - Set Success Codes to: 0,3010
echo   2. Command Step:
echo      - Use pdq\PDQ-CommandStep.bat or call:
echo        Install-NetFx35.bat /source:"\\YourServer\Share\netfx35for26h2"
echo   3. PowerShell Step:
echo      - Use pdq\PDQ-PowerShellStep.ps1 with the package folder attached or $SourceDir configured.
echo.
set "EXIT_CODE=2"
goto :finish

:: ============================================================================
:: Subroutine: probe a root directory for Install-NetFx35.ps1 and sxs payloads
:: ============================================================================
:probe_root
set "CAND=%~1"
if "%CAND%"=="" goto :eof
if "%CAND:~-1%"=="\" set "CAND=%CAND:~0,-1%"

if not defined FOUND_PS1 (
    if exist "%CAND%\Install-NetFx35.ps1" set "FOUND_PS1=%CAND%\Install-NetFx35.ps1"
)
if not defined FOUND_PS1 (
    if exist "%CAND%\..\Install-NetFx35.ps1" (
        for %%P in ("%CAND%\..\Install-NetFx35.ps1") do set "FOUND_PS1=%%~fP"
    )
)

if not defined FOUND_PAYLOAD_DIR (
    if exist "%CAND%\sxs\%PRIMARY_CAB%"   set "FOUND_PAYLOAD_DIR=%CAND%\sxs"
)
if not defined FOUND_PAYLOAD_DIR (
    if exist "%CAND%\sxs\%PRIMARY_PART1%" set "FOUND_PAYLOAD_DIR=%CAND%\sxs"
)
if not defined FOUND_PAYLOAD_DIR (
    if exist "%CAND%\%PRIMARY_CAB%"       set "FOUND_PAYLOAD_DIR=%CAND%"
)
if not defined FOUND_PAYLOAD_DIR (
    if exist "%CAND%\%PRIMARY_PART1%"     set "FOUND_PAYLOAD_DIR=%CAND%"
)
goto :eof

:: ============================================================================
:: Subroutine: built-in zero-dependency offline DISM installer (fallback if
:: Install-NetFx35.ps1 was not copied into PDQ's exec directory)
:: ============================================================================
:batch_offline_install
set "SRC_DIR=%~1"
set "STAGE_DIR=%SystemRoot%\Temp\NetFx35-26H2-Sxs_%RANDOM%_%RANDOM%"
set "DISM_LOG=%SystemRoot%\Temp\NetFx35-26H2-Batch_%RANDOM%.dism.log"

mkdir "%STAGE_DIR%" >nul 2>&1
if errorlevel 1 (
    set "STAGE_DIR=%TEMP%\NetFx35-26H2-Sxs_%RANDOM%_%RANDOM%"
    set "DISM_LOG=%TEMP%\NetFx35-26H2-Batch_%RANDOM%.dism.log"
    mkdir "%STAGE_DIR%" >nul 2>&1
)

echo [STEP] Staging offline NetFx3 payloads to local folder: "%STAGE_DIR%"

for %%M in (
    "FoDMetadata_Client.cab"
    "Microsoft-Windows-FodMetadataServicing-Desktop-CompDB-Package.cab"
    "Microsoft-Windows-FodMetadataServicing-Desktop-Metadata-Package.cab"
) do (
    if exist "%SRC_DIR%\%%~M" copy /y "%SRC_DIR%\%%~M" "%STAGE_DIR%\%%~M" >nul
)

if exist "%SRC_DIR%\%PRIMARY_CAB%" (
    copy /y "%SRC_DIR%\%PRIMARY_CAB%" "%STAGE_DIR%\%PRIMARY_CAB%" >nul
    if errorlevel 1 (
        echo [ERROR] Failed to copy %PRIMARY_CAB% from "%SRC_DIR%".
        rd /s /q "%STAGE_DIR%" >nul 2>&1
        exit /b 13
    )
) else (
    for %%N in (01 02 03 04) do (
        if not exist "%SRC_DIR%\%PRIMARY_CAB%.part%%N" (
            echo [ERROR] Missing split payload part: "%SRC_DIR%\%PRIMARY_CAB%.part%%N"
            rd /s /q "%STAGE_DIR%" >nul 2>&1
            exit /b 13
        )
    )
    echo [STEP] Reassembling .part01-.part04 into "%STAGE_DIR%\%PRIMARY_CAB%"...
    copy /b "%SRC_DIR%\%PRIMARY_CAB%.part01"+"%SRC_DIR%\%PRIMARY_CAB%.part02"+"%SRC_DIR%\%PRIMARY_CAB%.part03"+"%SRC_DIR%\%PRIMARY_CAB%.part04" "%STAGE_DIR%\%PRIMARY_CAB%" >nul
    if errorlevel 1 (
        echo [ERROR] Failed to reassemble split CAB parts.
        rd /s /q "%STAGE_DIR%" >nul 2>&1
        exit /b 13
    )
)

if "%VERIFY%"=="1" (
    echo [OK] Offline payload staging check succeeded in /verify mode.
    rd /s /q "%STAGE_DIR%" >nul 2>&1
    exit /b 0
)

echo [STEP] Stage 1/3: Enabling NetFx3 offline via DISM /Enable-Feature (/LimitAccess)...
"%DISM_EXE%" /Online /Enable-Feature /FeatureName:NetFx3 /All /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
set "D_RC=%errorlevel%"
if "%D_RC%"=="0" goto :batch_post
if "%D_RC%"=="3010" goto :batch_post

echo [WARN] Stage 1 returned %D_RC%. Falling back to Stage 2/3: DISM /Add-Package...
"%DISM_EXE%" /Online /Add-Package /PackagePath:"%STAGE_DIR%\%PRIMARY_CAB%" /NoRestart /LogPath:"%DISM_LOG%"
set "D_RC=%errorlevel%"
if "%D_RC%"=="0" goto :batch_stage2b
if "%D_RC%"=="3010" goto :batch_stage2b

echo [WARN] Stage 2 returned %D_RC%. Falling back to Stage 3/3: DISM /Add-Capability...
"%DISM_EXE%" /Online /Add-Capability /CapabilityName:NetFX3~~~~ /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
set "D_RC=%errorlevel%"
goto :batch_post

:batch_stage2b
"%DISM_EXE%" /Online /Enable-Feature /FeatureName:NetFx3 /All /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
set "D_RC2=%errorlevel%"
if "%D_RC2%"=="3010" set "D_RC=3010"
if not "%D_RC2%"=="0" if not "%D_RC2%"=="3010" set "D_RC=%D_RC2%"

:batch_post
if "%WCF%"=="1" (
    if "%D_RC%"=="0" (
        "%DISM_EXE%" /Online /Enable-Feature /FeatureName:WCF-HTTP-Activation /All /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
        "%DISM_EXE%" /Online /Enable-Feature /FeatureName:WCF-NonHTTP-Activation /All /Source:"%STAGE_DIR%" /LimitAccess /NoRestart /LogPath:"%DISM_LOG%"
    )
)

rd /s /q "%STAGE_DIR%" >nul 2>&1
if "%D_RC%"=="0" (
    echo [OK] .NET Framework 3.5 offline installation completed ^(Exit Code: 0^).
) else if "%D_RC%"=="3010" (
    echo [OK] .NET Framework 3.5 offline installation succeeded; reboot required ^(Exit Code: 3010^).
) else (
    echo [ERROR] Offline DISM installation failed ^(Exit Code: %D_RC%^). See "%DISM_LOG%".
)
exit /b %D_RC%

:: ============================================================================
:: Finish & exit with exact code (only pause when truly interactive)
:: ============================================================================
:finish
if "%NONINTERACTIVE%"=="0" (
    echo.
    if "%EXIT_CODE%"=="0" (
        echo ============================================================================
        echo  Installation completed successfully ^(Exit Code: 0^).
        echo ============================================================================
    ) else if "%EXIT_CODE%"=="3010" (
        echo ============================================================================
        echo  Installation succeeded. Please RESTART Windows to finish ^(Exit Code: 3010^).
        echo ============================================================================
    ) else (
        echo ============================================================================
        echo  Installation failed ^(Exit Code: %EXIT_CODE%^). Review logs in %%TEMP%%.
        echo ============================================================================
    )
    echo.
    pause
)

exit /b %EXIT_CODE%
