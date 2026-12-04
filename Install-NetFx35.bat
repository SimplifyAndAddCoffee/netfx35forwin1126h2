@echo off
setlocal EnableExtensions

:: ============================================================================
:: Offline Standalone Installer for Microsoft .NET Framework 3.5
:: Target OS: Windows 11 26H2 (Build 10.0.26300.1 / Germanium 26100-26300 x64)
:: Uses bundled Microsoft-signed offline CAB payloads in .\sxs\ (no WU/WSUS)
:: ============================================================================

set "QUIET=0"
set "VERIFY=0"
set "PS_ARGS="

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="/q"         (set "QUIET=1"  & set "PS_ARGS=%PS_ARGS% -Quiet" & shift & goto :parse_args)
if /i "%~1"=="/quiet"     (set "QUIET=1"  & set "PS_ARGS=%PS_ARGS% -Quiet" & shift & goto :parse_args)
if /i "%~1"=="-q"         (set "QUIET=1"  & set "PS_ARGS=%PS_ARGS% -Quiet" & shift & goto :parse_args)
if /i "%~1"=="-quiet"     (set "QUIET=1"  & set "PS_ARGS=%PS_ARGS% -Quiet" & shift & goto :parse_args)
if /i "%~1"=="/norestart" (set "PS_ARGS=%PS_ARGS% -NoRestart" & shift & goto :parse_args)
if /i "%~1"=="-norestart" (set "PS_ARGS=%PS_ARGS% -NoRestart" & shift & goto :parse_args)
if /i "%~1"=="/verify"    (set "VERIFY=1" & set "PS_ARGS=%PS_ARGS% -VerifyOnly" & shift & goto :parse_args)
if /i "%~1"=="-verify"    (set "VERIFY=1" & set "PS_ARGS=%PS_ARGS% -VerifyOnly" & shift & goto :parse_args)
if /i "%~1"=="-verifyonly" (set "VERIFY=1" & set "PS_ARGS=%PS_ARGS% -VerifyOnly" & shift & goto :parse_args)
if /i "%~1"=="/force"     (set "PS_ARGS=%PS_ARGS% -Force" & shift & goto :parse_args)
if /i "%~1"=="-force"     (set "PS_ARGS=%PS_ARGS% -Force" & shift & goto :parse_args)
if /i "%~1"=="/wcf"       (set "PS_ARGS=%PS_ARGS% -EnableWcfActivation" & shift & goto :parse_args)
if /i "%~1"=="-wcf"       (set "PS_ARGS=%PS_ARGS% -EnableWcfActivation" & shift & goto :parse_args)
if /i "%~1"=="/?"         goto :show_help
if /i "%~1"=="/h"         goto :show_help
if /i "%~1"=="/help"      goto :show_help
if /i "%~1"=="-h"         goto :show_help
if /i "%~1"=="--help"     goto :show_help

echo [ERROR] Unknown option: %~1
echo Run "%~nx0 /?" for usage.
exit /b 87

:show_help
echo.
echo Microsoft .NET Framework 3.5 Offline Standalone Installer (Windows 11 26H2 / 10.0.26300)
echo.
echo Usage: %~nx0 [options]
echo.
echo Options:
echo   /q, /quiet      Unattended silent installation (must already be elevated)
echo   /norestart      Do not restart automatically (returns 3010 if reboot needed)
echo   /verify         Verify OS compatibility, CAB SHA-256 hashes, and NetFx3 status only
echo   /wcf            Also enable WCF-HTTP-Activation and WCF-NonHTTP-Activation offline
echo   /force          Override OS build range check
echo   /?, /help       Show this help message
echo.
echo Exit Codes:
echo   0               Installed and verified (no restart required)
echo   3010            Installed successfully; restart required to complete activation
echo   Non-zero        Error (see log file in %%TEMP%%\NetFx35-26H2-Install_*.log)
echo.
exit /b 0

:args_done
:: Resolve native 64-bit PowerShell even if launched from a 32-bit process (WOW64)
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 (
    if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" (
        set "PS_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    )
)

:: Check Administrator privileges unless running in /verify mode
if "%VERIFY%"=="0" (
    net session >nul 2>&1
    if errorlevel 1 (
        if "%QUIET%"=="1" (
            echo [ERROR] Administrator privileges are required in /quiet mode.
            exit /b 5
        )
        echo Requesting Administrator privileges via UAC...
        set "BAT_SELF=%~f0"
        set "BAT_ARGS=%*"
        "%PS_EXE%" -NoLogo -NoProfile -Command "try { $a = '/c \"\"' + $env:BAT_SELF + '\" ' + $env:BAT_ARGS + '\"'; $p = Start-Process -FilePath $env:ComSpec -ArgumentList $a -Verb RunAs -Wait -PassThru; exit $p.ExitCode } catch { exit 1223 }"
        exit /b %errorlevel%
    )
)

:: Support running from local drives, spaces in paths, and UNC network shares
pushd "%~dp0" >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Failed to switch to installer directory: "%~dp0"
    exit /b 3
)

if not exist "Install-NetFx35.ps1" (
    echo [ERROR] Missing Install-NetFx35.ps1 in "%CD%"
    popd
    exit /b 2
)

set "HAS_PAYLOAD=0"
if exist "sxs\Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab" set "HAS_PAYLOAD=1"
if exist "sxs\Microsoft-Windows-NetFx3-OnDemand-Package~31bf3856ad364e35~amd64~~.cab.part01" set "HAS_PAYLOAD=1"
if "%HAS_PAYLOAD%"=="0" (
    echo [ERROR] Missing offline NetFx3 payload ^(.cab or .cab.part01^) in "%CD%\sxs\"
    popd
    exit /b 2
)

"%PS_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%CD%\Install-NetFx35.ps1" %PS_ARGS%
set "EXIT_CODE=%errorlevel%"

popd

if "%QUIET%"=="0" (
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
