@echo off
setlocal EnableExtensions EnableDelayedExpansion
REM Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

title Quota - Regenerative Release Builder
echo.
echo ============================================================
echo   Quota - Regenerative Rust Builder
echo ============================================================
echo.

if /i "%~1"=="--update" (
    echo [UPDATE] Downloading latest build_quota.bat from GitHub...
    set "QUOTA_SELF=%~f0"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri 'https://raw.githubusercontent.com/honeypie3301/Quota/main/build_quota.bat' -OutFile ($env:QUOTA_SELF + '.tmp'); Move-Item -Force ($env:QUOTA_SELF + '.tmp') $env:QUOTA_SELF"
    if errorlevel 1 (
        echo [ERROR] Could not update build_quota.bat from GitHub.
        goto :fail
    )
    echo [UPDATE] Updated build_quota.bat. Starting build...
    cmd /c ""%~f0" %~2"
    exit /b !errorlevel!
)

set "BUILD_DIR=%TEMP%\quota_build"
if "%BUILD_DIR:~-1%"=="\" set "BUILD_DIR=%BUILD_DIR:~0,-1%"

if not exist "%BUILD_DIR%" mkdir "%BUILD_DIR%"
if errorlevel 1 (
    echo [ERROR] Could not create build directory "%BUILD_DIR%".
    goto :fail
)

echo [1/4] Syncing and regenerating Rust workspace in "%BUILD_DIR%"...
set "QUOTA_BAT=%~f0"
set "QUOTA_DEST=%BUILD_DIR%"
powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand JABFAHIAcgBvAHIAQQBjAHQAaQBvAG4AUAByAGUAZgBlAHIAZQBuAGMAZQAgAD0AIAAnAFMAdABvAHAAJwAKACQAYgBhAHQAUABhAHQAaAAgAD0AIAAkAGUAbgB2ADoAUQBVAE8AVABBAF8AQgBBAFQACgAkAGQAZQBzAHQAIAA9ACAAJABlAG4AdgA6AFEAVQBPAFQAQQBfAEQARQBTAFQACgAkAGIAYQB0ACAAPQAgAFsAUwB5AHMAdABlAG0ALgBJAE8ALgBGAGkAbABlAF0AOgA6AFIAZQBhAGQAQQBsAGwAVABlAHgAdAAoACQAYgBhAHQAUABhAHQAaAAsACAAWwBTAHkAcwB0AGUAbQAuAFQAZQB4AHQALgBFAG4AYwBvAGQAaQBuAGcAXQA6ADoAVQBUAEYAOAApAC4AUgBlAHAAbABhAGMAZQAoACIAYAByAGAAbgAiACwAIAAiAGAAbgAiACkACgAkAHUAdABmADgAIAA9ACAAWwBTAHkAcwB0AGUAbQAuAFQAZQB4AHQALgBVAFQARgA4AEUAbgBjAG8AZABpAG4AZwBdADoAOgBuAGUAdwAoACQAZgBhAGwAcwBlACkACgAkAHMAaABhACAAPQAgAFsAUwB5AHMAdABlAG0ALgBTAGUAYwB1AHIAaQB0AHkALgBDAHIAeQBwAHQAbwBnAHIAYQBwAGgAeQAuAFMASABBADIANQA2AF0AOgA6AEMAcgBlAGEAdABlACgAKQAKACQAYwBoAGEAbgBnAGUAZAAgAD0AIAAwAAoAZgB1AG4AYwB0AGkAbwBuACAAUwB5AG4AYwAtAEIAeQB0AGUAcwAoAFsAcwB0AHIAaQBuAGcAXQAkAHIAZQBsACwAIABbAGIAeQB0AGUAWwBdAF0AJAB3AGEAbgB0AEIAeQB0AGUAcwApACAAewAKACAAIAAkAHQAYQByAGcAZQB0ACAAPQAgAFsAUwB5AHMAdABlAG0ALgBJAE8ALgBQAGEAdABoAF0AOgA6AEMAbwBtAGIAaQBuAGUAKAAkAGQAZQBzAHQALAAgACQAcgBlAGwALgBSAGUAcABsAGEAYwBlACgAJwAvACcALAAgACcAXAAnACkAKQAKACAAIAAkAGQAaQByACAAPQAgAFsAUwB5AHMAdABlAG0ALgBJAE8ALgBQAGEAdABoAF0AOgA6AEcAZQB0AEQAaQByAGUAYwB0AG8AcgB5AE4AYQBtAGUAKAAkAHQAYQByAGcAZQB0ACkACgAgACAAaQBmACAAKAAtAG4AbwB0ACAAWwBTAHkAcwB0AGUAbQAuAEkATwAuAEQAaQByAGUAYwB0AG8AcgB5AF0AOgA6AEUAeABpAHMAdABzACgAJABkAGkAcgApACkAIAB7ACAAWwBTAHkAcwB0AGUAbQAuAEkATwAuAEQAaQByAGUAYwB0AG8AcgB5AF0AOgA6AEMAcgBlAGEAdABlAEQAaQByAGUAYwB0AG8AcgB5ACgAJABkAGkAcgApACAAfAAgAE8AdQB0AC0ATgB1AGwAbAAgAH0ACgAgACAAJABuAGUAZQBkACAAPQAgACQAdAByAHUAZQAKACAAIABpAGYAIAAoAFsAUwB5AHMAdABlAG0ALgBJAE8ALgBGAGkAbABlAF0AOgA6AEUAeABpAHMAdABzACgAJAB0AGEAcgBnAGUAdAApACkAIAB7AAoAIAAgACAAIAAkAGMAdQByAEIAeQB0AGUAcwAgAD0AIABbAFMAeQBzAHQAZQBtAC4ASQBPAC4ARgBpAGwAZQBdADoAOgBSAGUAYQBkAEEAbABsAEIAeQB0AGUAcwAoACQAdABhAHIAZwBlAHQAKQAKACAAIAAgACAAaQBmACAAKAAkAGMAdQByAEIAeQB0AGUAcwAuAEwAZQBuAGcAdABoACAALQBlAHEAIAAkAHcAYQBuAHQAQgB5AHQAZQBzAC4ATABlAG4AZwB0AGgAKQAgAHsACgAgACAAIAAgACAAIAAkAGgAMQAgAD0AIABbAFMAeQBzAHQAZQBtAC4AQgBpAHQAQwBvAG4AdgBlAHIAdABlAHIAXQA6ADoAVABvAFMAdAByAGkAbgBnACgAJABzAGgAYQAuAEMAbwBtAHAAdQB0AGUASABhAHMAaAAoACQAYwB1AHIAQgB5AHQAZQBzACkAKQAKACAAIAAgACAAIAAgACQAaAAyACAAPQAgAFsAUwB5AHMAdABlAG0ALgBCAGkAdABDAG8AbgB2AGUAcgB0AGUAcgBdADoAOgBUAG8AUwB0AHIAaQBuAGcAKAAkAHMAaABhAC4AQwBvAG0AcAB1AHQAZQBIAGEAcwBoACgAJAB3AGEAbgB0AEIAeQB0AGUAcwApACkACgAgACAAIAAgACAAIABpAGYAIAAoACQAaAAxACAALQBlAHEAIAAkAGgAMgApACAAewAgACQAbgBlAGUAZAAgAD0AIAAkAGYAYQBsAHMAZQAgAH0ACgAgACAAIAAgAH0ACgAgACAAfQAKACAAIABpAGYAIAAoACQAbgBlAGUAZAApACAAewAKACAAIAAgACAAWwBTAHkAcwB0AGUAbQAuAEkATwAuAEYAaQBsAGUAXQA6ADoAVwByAGkAdABlAEEAbABsAEIAeQB0AGUAcwAoACQAdABhAHIAZwBlAHQALAAgACQAdwBhAG4AdABCAHkAdABlAHMAKQAKACAAIAAgACAAVwByAGkAdABlAC0ASABvAHMAdAAgACgAJwAgACAAIAAgACAAIABTAHkAbgBjAGUAZAAgACcAIAArACAAJAByAGUAbAApAAoAIAAgACAAIAAkAHMAYwByAGkAcAB0ADoAYwBoAGEAbgBnAGUAZAArACsACgAgACAAfQAKAH0ACgAkAHAAMQAgAD0AIAAnACMAIwAjAF8AXwBRAFUATwBUAEEAXwAnACAAKwAgACcARgBJAEwARQBfAEIARQBHAEkATgA6ACcACgAkAHAAMgAgAD0AIAAnACMAIwAjAF8AXwBRAFUATwBUAEEAXwAnACAAKwAgACcARgBJAEwARQBfAEUATgBEADoAJwAKACQAaQAgAD0AIAAwAAoAdwBoAGkAbABlACAAKAAoACQAcwAgAD0AIAAkAGIAYQB0AC4ASQBuAGQAZQB4AE8AZgAoACQAcAAxACwAIAAkAGkAKQApACAALQBnAGUAIAAwACkAIAB7AAoAIAAgACQAbgBsACAAPQAgACQAYgBhAHQALgBJAG4AZABlAHgATwBmACgAIgBgAG4AIgAsACAAJABzACkACgAgACAAaQBmACAAKAAkAG4AbAAgAC0AbAB0ACAAMAApACAAewAgAGIAcgBlAGEAawAgAH0ACgAgACAAJAByAGUAbAAgAD0AIAAkAGIAYQB0AC4AUwB1AGIAcwB0AHIAaQBuAGcAKAAkAHMAIAArACAAJABwADEALgBMAGUAbgBnAHQAaAAsACAAJABuAGwAIAAtACAAJABzACAALQAgACQAcAAxAC4ATABlAG4AZwB0AGgAKQAuAFQAcgBpAG0AKAApAAoAIAAgACQAZQAgAD0AIAAkAGIAYQB0AC4ASQBuAGQAZQB4AE8AZgAoACQAcAAyACAAKwAgACQAcgBlAGwALAAgACQAbgBsACkACgAgACAAaQBmACAAKAAkAGUAIAAtAGwAdAAgADAAKQAgAHsAIAB0AGgAcgBvAHcAIAAoACcATQBpAHMAcwBpAG4AZwAgAGUAbgBkACAAbQBhAHIAawBlAHIAIABmAG8AcgAgACcAIAArACAAJAByAGUAbAApACAAfQAKACAAIAAkAGIAbwBkAHkAIAA9ACAAJABiAGEAdAAuAFMAdQBiAHMAdAByAGkAbgBnACgAJABuAGwAIAArACAAMQAsACAAJABlACAALQAgACQAbgBsACAALQAgADEAKQAuAFQAcgBpAG0ARQBuAGQAKAAiAGAAcgAiACwAIAAiAGAAbgAiACkAIAArACAAIgBgAG4AIgAKACAAIABTAHkAbgBjAC0AQgB5AHQAZQBzACAAJAByAGUAbAAgACQAdQB0AGYAOAAuAEcAZQB0AEIAeQB0AGUAcwAoACQAYgBvAGQAeQApAAoAIAAgACQAaQAgAD0AIAAkAGUAIAArACAAKAAkAHAAMgAgACsAIAAkAHIAZQBsACkALgBMAGUAbgBnAHQAaAAKAH0ACgAkAGIAMQAgAD0AIAAnACMAIwAjAF8AXwBRAFUATwBUAEEAXwAnACAAKwAgACcAQgA2ADQAXwBCAEUARwBJAE4AOgAnAAoAJABiADIAIAA9ACAAJwAjACMAIwBfAF8AUQBVAE8AVABBAF8AJwAgACsAIAAnAEIANgA0AF8ARQBOAEQAOgAnAAoAJABpACAAPQAgADAACgB3AGgAaQBsAGUAIAAoACgAJABzACAAPQAgACQAYgBhAHQALgBJAG4AZABlAHgATwBmACgAJABiADEALAAgACQAaQApACkAIAAtAGcAZQAgADAAKQAgAHsACgAgACAAJABuAGwAIAA9ACAAJABiAGEAdAAuAEkAbgBkAGUAeABPAGYAKAAiAGAAbgAiACwAIAAkAHMAKQAKACAAIABpAGYAIAAoACQAbgBsACAALQBsAHQAIAAwACkAIAB7ACAAYgByAGUAYQBrACAAfQAKACAAIAAkAHIAZQBsACAAPQAgACQAYgBhAHQALgBTAHUAYgBzAHQAcgBpAG4AZwAoACQAcwAgACsAIAAkAGIAMQAuAEwAZQBuAGcAdABoACwAIAAkAG4AbAAgAC0AIAAkAHMAIAAtACAAJABiADEALgBMAGUAbgBnAHQAaAApAC4AVAByAGkAbQAoACkACgAgACAAJABlACAAPQAgACQAYgBhAHQALgBJAG4AZABlAHgATwBmACgAJABiADIAIAArACAAJAByAGUAbAAsACAAJABuAGwAKQAKACAAIABpAGYAIAAoACQAZQAgAC0AbAB0ACAAMAApACAAewAgAHQAaAByAG8AdwAgACgAJwBNAGkAcwBzAGkAbgBnACAAZQBuAGQAIABtAGEAcgBrAGUAcgAgAGYAbwByACAAJwAgACsAIAAkAHIAZQBsACkAIAB9AAoAIAAgACQAYgA2ADQAIAA9ACAAKAAkAGIAYQB0AC4AUwB1AGIAcwB0AHIAaQBuAGcAKAAkAG4AbAAgACsAIAAxACwAIAAkAGUAIAAtACAAJABuAGwAIAAtACAAMQApACAALQByAGUAcABsAGEAYwBlACAAJwBcAHMAJwAsACAAJwAnACkACgAgACAAUwB5AG4AYwAtAEIAeQB0AGUAcwAgACQAcgBlAGwAIAAoAFsAUwB5AHMAdABlAG0ALgBDAG8AbgB2AGUAcgB0AF0AOgA6AEYAcgBvAG0AQgBhAHMAZQA2ADQAUwB0AHIAaQBuAGcAKAAkAGIANgA0ACkAKQAKACAAIAAkAGkAIAA9ACAAJABlACAAKwAgACgAJABiADIAIAArACAAJAByAGUAbAApAC4ATABlAG4AZwB0AGgACgB9AAoAVwByAGkAdABlAC0ASABvAHMAdAAgACgAJwAgACAAIAAgACAAIABWAGUAcgBpAGYAaQBlAGQAIABzAG8AdQByAGMAZQAgAHQAcgBlAGUAIAAoACcAIAArACAAJABjAGgAYQBuAGcAZQBkACAAKwAgACcAIAB1AHAAZABhAHQAZQBkACkALgAnACkA
if errorlevel 1 (
    echo [ERROR] Failed to extract embedded Rust sources.
    goto :fail
)

:step_2
echo [2/4] Checking Rust toolchain...
set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
where cargo >nul 2>&1
if errorlevel 1 (
    echo       Rust not found. Installing rustup automatically...
    where winget >nul 2>&1
    if not errorlevel 1 (
        winget install -e --id Rustlang.Rustup --accept-package-agreements --accept-source-agreements --silent
        set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
    )
    where cargo >nul 2>&1
    if errorlevel 1 (
        echo       Downloading rustup-init.exe...
        powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri 'https://win.rustup.rs/x86_64' -OutFile ($env:TEMP + '\quota_rustup_init.exe')"
        if errorlevel 1 (
            echo [ERROR] Could not download rustup-init.exe. Check your internet connection.
            goto :fail
        )
        "%TEMP%\quota_rustup_init.exe" -y --default-toolchain stable --profile minimal
        if errorlevel 1 (
            echo [ERROR] rustup-init.exe failed.
            goto :fail
        )
        del /q "%TEMP%\quota_rustup_init.exe" >nul 2>&1
        set "PATH=%USERPROFILE%\.cargo\bin;%PATH%"
    )
)

where cargo >nul 2>&1
if errorlevel 1 (
    echo [ERROR] cargo is still unavailable after rustup setup.
    goto :fail
)

rustc --version >nul 2>&1
if errorlevel 1 (
    echo       No active default Rust toolchain detected. Installing stable...
    rustup toolchain install stable --profile minimal
    if errorlevel 1 (
        echo [ERROR] Failed to install stable Rust toolchain.
        goto :fail
    )
    rustup default stable
)

echo [3/4] Checking MSVC C++ Build Tools (linker)...
set "HAS_VC="
where link >nul 2>&1
if not errorlevel 1 set "HAS_VC=1"

if not defined HAS_VC (
    set "VS_DIR="
    if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" (
        for /f "usebackq delims=" %%V in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_DIR=%%V"
    )
    if not defined VS_DIR if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat" set "VS_DIR=%ProgramFiles(x86)%\Microsoft Visual Studio\2022\BuildTools"
    if not defined VS_DIR if exist "%ProgramFiles%\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" set "VS_DIR=%ProgramFiles%\Microsoft Visual Studio\2022\Community"
    if not defined VS_DIR if exist "%ProgramFiles%\Microsoft Visual Studio\2022\Professional\VC\Auxiliary\Build\vcvars64.bat" set "VS_DIR=%ProgramFiles%\Microsoft Visual Studio\2022\Professional"
    if not defined VS_DIR if exist "%ProgramFiles%\Microsoft Visual Studio\2022\Enterprise\VC\Auxiliary\Build\vcvars64.bat" set "VS_DIR=%ProgramFiles%\Microsoft Visual Studio\2022\Enterprise"

    if defined VS_DIR if exist "!VS_DIR!\VC\Auxiliary\Build\vcvars64.bat" (
        call "!VS_DIR!\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
        where link >nul 2>&1
        if not errorlevel 1 set "HAS_VC=1"
    )
)

if not defined HAS_VC (
    echo       MSVC Build Tools not found. Installing VCTools automatically...
    where winget >nul 2>&1
    if not errorlevel 1 (
        winget install -e --id Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended" --accept-package-agreements --accept-source-agreements
    ) else (
        powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri 'https://aka.ms/vs/17/release/vs_BuildTools.exe' -OutFile ($env:TEMP + '\quota_vs_buildtools.exe')"
        if errorlevel 1 (
            echo [ERROR] Could not download Visual Studio Build Tools installer.
            goto :fail
        )
        "%TEMP%\quota_vs_buildtools.exe" --quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended
        del /q "%TEMP%\quota_vs_buildtools.exe" >nul 2>&1
    )
    if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" (
        for /f "usebackq delims=" %%V in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_DIR=%%V"
        if defined VS_DIR if exist "!VS_DIR!\VC\Auxiliary\Build\vcvars64.bat" call "!VS_DIR!\VC\Auxiliary\Build\vcvars64.bat" >nul 2>&1
    )
)

echo [4/4] Building Quota release binary (quota.exe)...
set "CARGO_INCREMENTAL=0"
pushd "%BUILD_DIR%" || goto :fail
REM Use Cargo fingerprints and cached dependencies. A running EXE may lock the normal output.
set "TARGET_DIR=%BUILD_DIR%\target"
set "QUOTA_RELEASE_EXE=%TARGET_DIR%\release\quota.exe"
powershell -NoProfile -Command "if (Test-Path -LiteralPath $env:QUOTA_RELEASE_EXE) { try { $stream = [IO.File]::Open($env:QUOTA_RELEASE_EXE, 'Open', 'ReadWrite', 'None'); $stream.Dispose() } catch { exit 1 } }"
if errorlevel 1 (
    echo       Previous release executable is locked. Using a separate build output...
    set "TARGET_DIR=%BUILD_DIR%\target\quota-builder"
)
cargo build --release --target-dir "!TARGET_DIR!"
if errorlevel 1 (
    echo       Online build failed, retrying with offline Cargo cache...
    cargo build --release --offline --target-dir "!TARGET_DIR!"
    if errorlevel 1 (
        popd
        echo.
        echo [ERROR] cargo build --release failed. See diagnostics above.
        goto :fail
    )
)
popd

set "RELEASE_EXE=%TARGET_DIR%\release\quota.exe"
if not exist "%RELEASE_EXE%" (
    echo [ERROR] Build finished but "%RELEASE_EXE%" was not found.
    goto :fail
)

set "OUT_DIR=%USERPROFILE%\Downloads"
for /f "tokens=2,*" %%A in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" /v "{374DE290-123F-4565-9164-39C4925E467B}" 2^>nul') do (
    call set "OUT_DIR=%%B"
)
if not exist "%OUT_DIR%" mkdir "%OUT_DIR%" >nul 2>&1
set "OUT_EXE=%OUT_DIR%\quota.exe"
copy /Y "%RELEASE_EXE%" "%OUT_EXE%" >nul 2>&1
if errorlevel 1 (
    echo       Existing quota.exe could not be replaced. Saving the new build separately...
    set "OUT_EXE=%OUT_DIR%\quota-new.exe"
    copy /Y "%RELEASE_EXE%" "!OUT_EXE!" >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] Could not copy the new executable. The build remains at "%RELEASE_EXE%".
        goto :fail
    )
)
echo.
echo ============================================================
echo   SUCCESS: "%OUT_EXE%"
echo ============================================================
if /i not "%~1"=="--no-pause" pause
exit /b 0

:fail
echo.
echo ============================================================
echo   BUILD FAILED - Review the error message above.
echo ============================================================
if /i not "%~1"=="--no-pause" pause
exit /b 1

REM ================== EMBEDDED REGENERATIVE PAYLOAD ==================
###__QUOTA_FILE_BEGIN:Cargo.toml
# Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

[package]
name = "quota"
version = "1.0.0"
edition = "2021"
build = "build.rs"
description = "Blazingly fast Windows desktop and CLI disk space analyzer with a colorful treemap, large-file cleanup, and duplicate file finder."

[dependencies]
clap = { version = "4.5", features = ["derive"] }
eframe = { version = "0.29", default-features = false, features = ["glow"] }
rayon = "1.10"
rfd = "0.15"
sha2 = "0.10"
trash = "5.1"

[build-dependencies]
winresource = "0.1"

[profile.release]
opt-level = 3
lto = "thin"
strip = true
panic = "abort"
###__QUOTA_FILE_END:Cargo.toml
###__QUOTA_FILE_BEGIN:build.rs
fn main() {
    println!("cargo:rerun-if-changed=assets/icon.ico");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        let mut res = winresource::WindowsResource::new();
        res.set_icon("assets/icon.ico");
        res.set_manifest(
            r#"<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0" xmlns:asmv3="urn:schemas-microsoft-com:asm.v3">
  <asmv3:application>
    <asmv3:windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2</dpiAwareness>
    </asmv3:windowsSettings>
  </asmv3:application>
</assembly>"#,
        );
        res.compile().expect("Failed to compile Windows icon resource");
    }
}
###__QUOTA_FILE_END:build.rs
###__QUOTA_FILE_BEGIN:src/main.rs
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod duplicates;
mod gui;
mod scanner;
mod treemap;

use clap::Parser;
use duplicates::find_duplicates;
use scanner::{format_bytes, scan_path, ScanCounters};
use std::path::PathBuf;

#[derive(Parser)]
#[command(
    name = "quota",
    version,
    about = "Blazingly fast Windows disk space analyzer, treemap visualizer, and duplicate finder"
)]
struct Cli {
    #[arg(help = "Drive or folder path to analyze (launches GUI if omitted)")]
    target: Option<PathBuf>,
    #[arg(long, default_value_t = 25, help = "Number of largest files to list")]
    top: usize,
    #[arg(long, help = "Scan for duplicate files using 3-stage parallel SHA-256")]
    duplicates: bool,
    #[arg(long, default_value_t = 1, help = "Minimum file size in MB for duplicate search")]
    min_mb: u64,
    #[arg(long, hide = true)]
    gui_scan: Option<PathBuf>,
}

#[cfg(windows)]
fn attach_parent_console() {
    extern "system" {
        fn AttachConsole(dw_process_id: u32) -> i32;
    }
    unsafe {
        let _ = AttachConsole(u32::MAX);
    }
}

fn main() {
    let cli = Cli::parse();
    if let Some(target) = cli.target {
        #[cfg(windows)]
        attach_parent_console();

        if !target.is_dir() {
            eprintln!("Directory not found: {}", target.display());
            std::process::exit(1);
        }

        let counters = ScanCounters::new();
        let report = scan_path(&target, &counters);
        println!(
            "Scanned {} files across {} dirs ({}) in {} ms (skipped {})",
            report.total_files,
            report.total_dirs,
            format_bytes(report.total_bytes),
            report.duration_ms,
            report.skipped_entries
        );

        let walk = counters.directory_walk_ms.load(std::sync::atomic::Ordering::Relaxed);
        let tree = counters.tree_ready_ms.load(std::sync::atomic::Ordering::Relaxed);
        println!("Engine: {} | Enumeration: {walk} ms | Tree: {} ms | Indexes: {} ms", report.scan_engine, tree.saturating_sub(walk), report.duration_ms.saturating_sub(tree));
        println!("\nTop {} largest files:", cli.top);
        for &fid in report.largest_files.iter().take(cli.top) {
            let node = &report.nodes[fid as usize];
            println!("  {:>10}  {}", format_bytes(node.size), report.node_rel_path(fid));
        }

        if cli.duplicates {
            let dup = find_duplicates(&report, cli.min_mb.saturating_mul(1024 * 1024));
            println!(
                "\nDuplicates: {} groups, {} reclaimable (hashed {} candidates in {} ms)",
                dup.groups.len(),
                format_bytes(dup.total_wasted_bytes),
                dup.hashed_candidates,
                dup.duration_ms
            );
            for g in dup.groups.iter().take(20) {
                println!(
                    "  [{} x {} = {} wasted] sha256:{}",
                    g.node_ids.len(),
                    format_bytes(g.size),
                    format_bytes(g.wasted_bytes),
                    g.hash_hex
                );
                for &id in &g.node_ids {
                    println!("      {}", report.node_rel_path(id));
                }
            }
        }
        return;
    }

    let icon = std::sync::Arc::new(eframe::egui::IconData {
        rgba: include_bytes!("../assets/icon_64.rgba").to_vec(),
        width: 64,
        height: 64,
    });

    let options = eframe::NativeOptions {
        renderer: eframe::Renderer::Glow,
        depth_buffer: 0,
        stencil_buffer: 0,
        multisampling: 0,
        viewport: eframe::egui::ViewportBuilder::default()
            .with_title("Quota")
            .with_icon(icon)
            .with_maximized(true)
            .with_min_inner_size([860.0, 640.0]),
        ..Default::default()
    };

    let initial_scan = cli.gui_scan;
    let _ = eframe::run_native(
        "Quota",
        options,
        Box::new(|cc| Ok(Box::new(gui::QuotaApp::new(cc, initial_scan)))),
    );
}
###__QUOTA_FILE_END:src/main.rs
###__QUOTA_FILE_BEGIN:src/scanner.rs
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::treemap::category_name;
use rayon::prelude::*;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::time::Instant;

pub const NO_PARENT: u32 = u32::MAX;

#[derive(Clone, Debug)]
pub struct DriveInfo {
    pub root: String,
    pub total_bytes: u64,
    pub free_bytes: u64,
}

#[derive(Clone, Debug)]
pub struct FsNode {
    pub parent: u32,
    pub is_dir: bool,
    pub size: u64,
    pub file_count: u32,
    pub dir_count: u32,
    pub(crate) name_chunk: u16,
    pub(crate) name_len: u16,
    pub(crate) name_off: u32,
    pub(crate) children_start: u32,
    pub(crate) children_len: u32,
}

impl FsNode {
    #[inline]
    pub fn has_children(&self) -> bool {
        self.children_len > 0
    }
}

#[inline]
fn ext_from_name(name: &str) -> &str {
    match name.rfind('.') {
        Some(idx) if idx > 0 && idx + 1 < name.len() => &name[idx + 1..],
        _ => "",
    }
}

#[derive(Clone, Debug)]
pub struct ExtensionStat {
    pub ext: Box<str>,
    pub category: &'static str,
    pub file_count: u32,
    pub total_bytes: u64,
}

#[derive(Clone, Debug)]
pub struct ScanReport {
    pub root: PathBuf,
    pub nodes: Vec<FsNode>,
    pub(crate) name_chunks: Vec<String>,
    pub(crate) children_arena: Vec<u32>,
    pub largest_files: Vec<u32>,
    pub extensions: Vec<ExtensionStat>,
    pub total_bytes: u64,
    pub total_files: u64,
    pub total_dirs: u64,
    pub skipped_entries: u64,
    pub duration_ms: u64,
    pub scan_engine: &'static str,
    pub cancelled: bool,
}

impl ScanReport {
    #[inline]
    pub fn node_name(&self, id: u32) -> &str {
        let Some(node) = self.nodes.get(id as usize) else {
            return "";
        };
        let Some(chunk) = self.name_chunks.get(node.name_chunk as usize) else {
            return "";
        };
        let start = node.name_off as usize;
        let end = start.saturating_add(node.name_len as usize);
        chunk.get(start..end).unwrap_or("")
    }

    #[inline]
    pub fn node_ext(&self, id: u32) -> &str {
        let Some(node) = self.nodes.get(id as usize) else {
            return "";
        };
        if node.is_dir {
            return "";
        }
        ext_from_name(self.node_name(id))
    }

    #[inline]
    pub fn node_children(&self, id: u32) -> &[u32] {
        let Some(node) = self.nodes.get(id as usize) else {
            return &[];
        };
        let start = node.children_start as usize;
        let end = start.saturating_add(node.children_len as usize);
        self.children_arena.get(start..end).unwrap_or(&[])
    }

    pub fn node_path(&self, mut id: u32) -> PathBuf {
        let mut parts: Vec<&str> = Vec::new();
        while let Some(node) = self.nodes.get(id as usize) {
            if node.parent == NO_PARENT {
                break;
            }
            parts.push(self.node_name(id));
            id = node.parent;
        }
        let mut out = self.root.clone();
        for part in parts.into_iter().rev() {
            out.push(part);
        }
        out
    }

    pub fn node_rel_path(&self, mut id: u32) -> String {
        let mut parts: Vec<&str> = Vec::new();
        while let Some(node) = self.nodes.get(id as usize) {
            if node.parent == NO_PARENT {
                break;
            }
            parts.push(self.node_name(id));
            id = node.parent;
        }
        parts.reverse();
        if parts.is_empty() {
            self.root.display().to_string()
        } else {
            parts.join(std::path::MAIN_SEPARATOR_STR)
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CleanupKind {
    Suggestions,
    Developer,
    OldFiles,
    SimilarNames,
    EmptyFolders,
    Downloads,
    Backups,
    Caches,
    Logs,
}

impl CleanupKind {
    pub const ALL: [Self; 9] = [
        Self::Suggestions, Self::Developer, Self::Downloads, Self::Backups, Self::Caches, Self::Logs,
        Self::OldFiles, Self::SimilarNames, Self::EmptyFolders,
    ];

    pub fn label(self) -> &'static str {
        match self {
            Self::Suggestions => "Cleanup suggestions",
            Self::Developer => "Developer cleanup",
            Self::OldFiles => "Old files",
            Self::SimilarNames => "Similar filenames",
            Self::EmptyFolders => "Empty folders",
            Self::Downloads => "Downloads & installers",
            Self::Backups => "Backups & archives",
            Self::Caches => "App & game caches",
            Self::Logs => "Logs & reports",
        }
    }
}

pub struct CleanupRow {
    pub id: u32,
    pub reason: String,
}

pub struct CleanupResult {
    pub rows: Vec<CleanupRow>,
    pub bytes: u64,
    pub unreadable: usize,
}

fn cleanup_allowed(path: &Path) -> bool {
    cleanup_allowed_with_install_cache(path, false)
}

fn cleanup_allowed_with_install_cache(path: &Path, allow_install_cache: bool) -> bool {
    if is_protected_system_path(path).is_some() {
        return false;
    }
    !path.components().any(|part| {
        let name = part.as_os_str().to_string_lossy();
        if allow_install_cache && (name.eq_ignore_ascii_case("program files") || name.eq_ignore_ascii_case("program files (x86)")) {
            return false;
        }
        ["windows", "program files", "program files (x86)", "programdata", "$recycle.bin",
            "system volume information", ".git", ".svn", ".hg"].iter()
            .any(|protected| name.eq_ignore_ascii_case(protected))
    })
}

fn has_named_child(report: &ScanReport, id: u32, names: &[&str]) -> bool {
    report.node_children(id).iter().any(|&child| {
        names.iter().any(|name| report.node_name(child).eq_ignore_ascii_case(name))
    })
}

fn ancestor_named(report: &ScanReport, mut id: u32, name: &str) -> bool {
    while let Some(node) = report.nodes.get(id as usize) {
        if report.node_name(id).eq_ignore_ascii_case(name) {
            return true;
        }
        id = node.parent;
    }
    false
}

fn cleanup_reason(report: &ScanReport, id: u32, kind: CleanupKind) -> Option<&'static str> {
    let node = &report.nodes[id as usize];
    let name = report.node_name(id);
    let name = name.to_ascii_lowercase();
    let parent = report.node_name(node.parent).to_ascii_lowercase();
    if kind == CleanupKind::Developer {
        if !node.is_dir {
            return None;
        }
        return match name.as_str() {
            "node_modules" => Some("Installed Node dependencies"),
            ".gradle" if has_named_child(report, node.parent, &["gradlew", "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]) => Some("Gradle project cache"),
            "caches" if parent == ".gradle" => Some("Gradle dependency cache"),
            "target" if has_named_child(report, node.parent, &["Cargo.toml"]) => Some("Rust build artifacts"),
            "target" if has_named_child(report, node.parent, &["pom.xml"]) => Some("Maven build output"),
            "dist" | ".turbo" | ".nuxt" | ".svelte-kit" if has_named_child(report, node.parent, &["package.json"]) => Some("JavaScript build output"),
            "_cacache" if parent == ".npm" || parent == "npm-cache" => Some("npm package cache"),
            "cache" if parent == "registry" && ancestor_named(report, node.parent, ".cargo") => Some("Cargo package cache"),
            "build" | "cmake-build-debug" | "cmake-build-release" if has_named_child(report, node.parent, &["CMakeLists.txt"]) => Some("CMake build output"),
            "build" if has_named_child(report, node.parent, &["build.gradle", "build.gradle.kts"]) => Some("Gradle build artifacts"),
            ".next" if has_named_child(report, node.parent, &["package.json"]) => Some("Next.js build output"),
            "__pycache__" | ".pytest_cache" | ".mypy_cache" | ".ruff_cache" => Some("Python cache"),
            _ => None,
        };
    }
    let ext = report.node_ext(id).to_ascii_lowercase();
    match kind {
        CleanupKind::Downloads => {
            return (!node.is_dir && ancestor_named(report, node.parent, "Downloads"))
                .then_some("Downloaded file; review before deleting");
        }
        CleanupKind::Backups => {
            return if node.is_dir { None } else if matches!(ext.as_str(),
                "bak" | "backup" | "old" | "orig" | "bkp") {
                Some("Backup or older copy; review")
            } else if matches!(ext.as_str(), "zip" | "7z" | "rar" | "tar" | "gz" | "iso" | "img") {
                Some("Archive or disk image; review")
            } else { None };
        }
        CleanupKind::Caches => {
            if !node.is_dir { return None; }
            return if matches!(name.as_str(), "cache" | "code cache" | "gpucache" | "shadercache" | "dawncache" | "grshadercache" | "d3dscache")
                && (ancestor_named(report, node.parent, "AppData") || ancestor_named(report, node.parent, "steamapps")) {
                Some("Application or game cache")
            } else if name == "downloading" && parent == "steamapps" {
                Some("Steam download staging; review")
            } else if name == "webcache" && ancestor_named(report, node.parent, "AppData") {
                Some("Application web cache")
            } else { None };
        }
        CleanupKind::Logs => {
            return if !node.is_dir && (matches!(ext.as_str(), "log" | "dmp" | "mdmp" | "etl")
                || (matches!(parent.as_str(), "logs" | "crashreports" | "crash-reports")
                    && matches!(ext.as_str(), "txt" | "json" | "gz"))) {
                Some("Log or diagnostic report; review")
            } else { None };
        }
        _ => {}
    }
    if node.is_dir {
        return match name.as_str() {
            "cache" | "code cache" | "gpucache" if parent == "default" || parent == "profile 1" || parent == "electron" => Some("Application cache"),
            "crashdumps" if parent == "local" => Some("Crash dumps"),
            "temp" if parent == "local" => Some("Temporary files"),
            _ => None,
        };
    }
    if ["tmp", "temp", "dmp", "mdmp"].iter().any(|e| ext.eq_ignore_ascii_case(e)) {
        return Some(if ext.eq_ignore_ascii_case("dmp") || ext.eq_ignore_ascii_case("mdmp") { "Crash dump" } else { "Temporary file" });
    }
    if ancestor_named(report, node.parent, "Downloads") && (ext.eq_ignore_ascii_case("msi") || ext.eq_ignore_ascii_case("msix")
        || (ext.eq_ignore_ascii_case("exe") && (name.contains("setup") || name.contains("install")))) {
        return Some("Downloaded installer");
    }
    None
}

fn numbered_copy_base(name: &str) -> Option<String> {
    let (stem, extension) = match name.rsplit_once('.') {
        Some((stem, ext)) if !stem.is_empty() => (stem, Some(ext)),
        _ => (name, None),
    };
    let stem = stem.strip_suffix(')')?;
    let (base, count) = stem.rsplit_once(" (")?;
    if base.is_empty() || count.is_empty() || !count.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some(match extension {
        Some(ext) => format!("{base}.{ext}"),
        None => base.to_owned(),
    }.to_ascii_lowercase())
}

pub fn is_empty_cleanup_directory(path: &Path) -> std::io::Result<bool> {
    let meta = std::fs::symlink_metadata(path)?;
    if !meta.is_dir() || meta.file_type().is_symlink() {
        return Ok(false);
    }
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        if meta.file_attributes() & 0x400 != 0 {
            return Ok(false);
        }
    }
    match std::fs::read_dir(path)?.next() {
        None => Ok(true),
        Some(Ok(_)) => Ok(false),
        Some(Err(error)) => Err(error),
    }
}

pub fn find_cleanup_candidates(
    report: &ScanReport,
    kind: CleanupKind,
    min_bytes: u64,
    min_days: u32,
    cancelled: &AtomicBool,
) -> Option<CleanupResult> {
    let mut rows = Vec::new();
    let mut unreadable = 0;
    match kind {
        CleanupKind::Suggestions | CleanupKind::Developer | CleanupKind::Downloads | CleanupKind::Backups | CleanupKind::Caches | CleanupKind::Logs => {
            // A selected directory includes its descendants, so never list both.
            let mut stack = Vec::new();
            stack.extend_from_slice(report.node_children(0));
            while let Some(id) = stack.pop() {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let node = &report.nodes[id as usize];
                if node.parent == NO_PARENT || node.size < min_bytes { continue; }
                if let Some(reason) = cleanup_reason(report, id, kind) {
                    let steam_cache = kind == CleanupKind::Caches
                        && node.is_dir
                        && report.node_name(node.parent).eq_ignore_ascii_case("steamapps")
                        && ancestor_named(report, node.parent, "Steam")
                        && ["shadercache", "downloading"].iter().any(|name| report.node_name(id).eq_ignore_ascii_case(name));
                    if cleanup_allowed_with_install_cache(&report.node_path(id), steam_cache) {
                        rows.push(CleanupRow { id, reason: reason.into() });
                        continue;
                    }
                }
                if node.is_dir { stack.extend_from_slice(report.node_children(id)); }
            }
        }
        CleanupKind::SimilarNames => {
            // Index only parents that contain numbered copies, and inspect each parent once.
            let mut parents: HashMap<u32, Vec<(u32, String)>> = HashMap::new();
            for &id in &report.largest_files {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let node = &report.nodes[id as usize];
                if node.parent != NO_PARENT && node.size >= min_bytes {
                    if let Some(base) = numbered_copy_base(report.node_name(id)) {
                        parents.entry(node.parent).or_default().push((id, base));
                    }
                }
            }
            for (parent, copies) in parents {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let originals: std::collections::HashSet<_> = report.node_children(parent).iter()
                    .filter(|&&id| !report.nodes[id as usize].is_dir)
                    .map(|&id| report.node_name(id).to_ascii_lowercase()).collect();
                let mut counts = HashMap::new();
                for (_, base) in &copies {
                    *counts.entry(base.clone()).or_insert(0usize) += 1;
                }
                for (id, base) in copies {
                    if (originals.contains(&base) || counts[&base] > 1) && cleanup_allowed(&report.node_path(id)) {
                        rows.push(CleanupRow { id, reason: "Numbered copy; compare contents".into() });
                    }
                }
            }
        }
        CleanupKind::OldFiles => {
            let now = std::time::SystemTime::now();
            for &id in &report.largest_files {
                if cancelled.load(Ordering::Relaxed) { return None; }
                let node = &report.nodes[id as usize];
                if node.size < min_bytes { continue; }
                if node.parent == NO_PARENT { continue; }
                let path = report.node_path(id);
                if !cleanup_allowed(&path) { continue; }
                match std::fs::symlink_metadata(&path).and_then(|m| {
                    if !m.is_file() || m.file_type().is_symlink() {
                        return Err(std::io::Error::other("File changed"));
                    }
                    m.modified()
                }) {
                    Ok(modified) => {
                        if let Ok(age) = now.duration_since(modified) {
                            let days = age.as_secs() / 86400;
                            if days >= min_days as u64 {
                                rows.push(CleanupRow { id, reason: format!("Modified {days} days ago") });
                            }
                        }
                    }
                    Err(_) => unreadable += 1,
                }
            }
        }
        CleanupKind::EmptyFolders => {
            for (id, node) in report.nodes.iter().enumerate().skip(1) {
                if cancelled.load(Ordering::Relaxed) { return None; }
                if !node.is_dir || node.parent == NO_PARENT || node.has_children() { continue; }
                let path = report.node_path(id as u32);
                if !cleanup_allowed(&path) { continue; }
                match is_empty_cleanup_directory(&path) {
                    Ok(true) => rows.push(CleanupRow { id: id as u32, reason: "Empty folder".into() }),
                    Ok(false) => {},
                    Err(_) => unreadable += 1,
                }
            }
        }
    }
    rows.sort_unstable_by_key(|row| (std::cmp::Reverse(report.nodes[row.id as usize].size), row.id));
    let bytes = rows.iter().map(|row| report.nodes[row.id as usize].size).sum();
    Some(CleanupResult { rows, bytes, unreadable })
}

#[derive(Clone, Copy)]
pub enum ScanPhase {
    Enumerating,
    ReadingMft,
    BuildingTree,
    Indexing,
}

pub struct ScanCounters {
    phase: AtomicU32,
    pub mft_records: AtomicU64,
    pub mft_total: AtomicU64,
    pub files: AtomicU64,
    pub dirs: AtomicU64,
    pub bytes: AtomicU64,
    pub cancel: AtomicBool,
    pub(crate) tree_ready_ms: AtomicU64,
    pub(crate) directory_walk_ms: AtomicU64,
}

impl ScanCounters {
    pub fn new() -> Self {
        Self {
            phase: AtomicU32::new(0),
            mft_records: AtomicU64::new(0),
            mft_total: AtomicU64::new(0),
            files: AtomicU64::new(0),
            dirs: AtomicU64::new(0),
            bytes: AtomicU64::new(0),
            cancel: AtomicBool::new(false),
            tree_ready_ms: AtomicU64::new(0),
            directory_walk_ms: AtomicU64::new(0),
        }
    }

    fn set_phase(&self, phase: ScanPhase) {
        self.phase.store(phase as u32, Ordering::Relaxed);
    }

    pub fn phase(&self) -> ScanPhase {
        match self.phase.load(Ordering::Relaxed) {
            1 => ScanPhase::ReadingMft,
            2 => ScanPhase::BuildingTree,
            3 => ScanPhase::Indexing,
            _ => ScanPhase::Enumerating,
        }
    }

    fn record_files(&self, count: usize, bytes: u64) {
        if count != 0 {
            self.files.fetch_add(count as u64, Ordering::Relaxed);
            self.bytes.fetch_add(bytes, Ordering::Relaxed);
        }
    }

    #[inline]
    pub fn request_cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }

    #[inline]
    pub fn is_cancelled(&self) -> bool {
        self.cancel.load(Ordering::Relaxed)
    }
}

pub fn is_protected_system_path(path: &Path) -> Option<&'static str> {
    let normalized = path
        .to_string_lossy()
        .replace('/', "\\")
        .to_ascii_lowercase();
    let trimmed = normalized.trim_end_matches('\\');

    if trimmed.len() <= 3 && trimmed.ends_with(':') {
        return Some("Drive root directory");
    }

    let rooted = trimmed.trim_start_matches('\\');
    let drive_relative = rooted.split_once(":\\").map_or(rooted, |(_, tail)| tail);
    let top = drive_relative.split('\\').next().unwrap_or("");
    if matches!(drive_relative, "program files" | "program files (x86)" | "programdata") {
        return Some("Windows application directory");
    }
    if matches!(top, "windows" | "boot" | "efi" | "recovery" | "system volume information" | "$recycle.bin" | "$extend" | "$winreagent" | "config.msi") {
        return Some("Protected Windows system directory");
    }

    let protected_segments = [
        ("\\windows\\system32", "Windows System32 directory"),
        ("\\windows\\syswow64", "Windows SysWOW64 directory"),
        ("\\windows\\winsxs", "Windows WinSxS component store"),
        ("\\windows\\boot", "Windows Boot files"),
        ("\\windows\\servicing", "Windows Servicing store"),
        ("\\windows\\softwaredistribution", "Windows Update files"),
        ("\\program files\\windowsapps", "WindowsApps system directory"),
        ("\\system volume information", "System Volume Information"),
        ("\\$recycle.bin", "System Recycle Bin folder"),
        ("\\boot\\bcd", "Boot Configuration Data"),
    ];
    for (seg, reason) in protected_segments {
        if trimmed.match_indices(seg).any(|(start, _)| {
            let end = start + seg.len();
            end == trimmed.len() || trimmed.as_bytes()[end] == b'\\'
        }) {
            return Some(reason);
        }
    }

    if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
        let lower = name.to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "pagefile.sys"
                | "hiberfil.sys"
                | "swapfile.sys"
                | "bootmgr"
                | "bootnxt"
                | "ntldr"
                | "$mft" | "$mftmirr" | "$logfile" | "$bitmap" | "$boot" | "$badclus"
                | "$secure" | "$upcase" | "$volume" | "$attrdef" | "$extend"
                | "dumpstack.log.tmp" | "dumpstack.log"
        ) {
            return Some("Critical Windows system file");
        }
        if lower == "windows" && trimmed.ends_with(":\\windows") {
            return Some("Windows OS root folder");
        }
    }
    None
}

#[inline]
fn push_u16_to_string(dst: &mut String, slice: &[u16]) -> (u32, u16) {
    let off = dst.len().min(u32::MAX as usize) as u32;
    let ascii_prefix = slice.iter().position(|&c| c >= 0x80).unwrap_or(slice.len());
    if ascii_prefix != 0 {
        let vec = unsafe { dst.as_mut_vec() };
        vec.reserve(slice.len());
        vec.extend(slice[..ascii_prefix].iter().map(|&c| c as u8));
    }
    for ch in std::char::decode_utf16(slice[ascii_prefix..].iter().copied()) {
        dst.push(ch.unwrap_or(char::REPLACEMENT_CHARACTER));
    }
    let len = (dst.len().saturating_sub(off as usize)).min(u16::MAX as usize) as u16;
    (off, len)
}

#[derive(Clone, Copy)]
struct RawFile {
    name_off: u32,
    name_len: u16,
    size: u64,
}

struct RawDirTree {
    name_off: u32,
    name_len: u16,
    dir_names: String,
    files: Vec<RawFile>,
    subdirs: Vec<RawDirTree>,
    skipped: u64,
    size: u64,
    sorted_children: Vec<u32>,
}

impl RawDirTree {
    #[inline]
    fn empty(name_off: u32, name_len: u16, skipped: u64) -> Self {
        Self {
            name_off,
            name_len,
            dir_names: String::new(),
            files: Vec::new(),
            subdirs: Vec::new(),
            skipped,
            size: 0,
            sorted_children: Vec::new(),
        }
    }
}

#[cfg(windows)]
mod win_fast {
    use super::{push_u16_to_string, RawDirTree, RawFile, ScanCounters};
    use rayon::prelude::*;
    use std::cell::RefCell;
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;
    use std::sync::atomic::Ordering;

    const INVALID_HANDLE_VALUE: isize = -1;
    const FILE_LIST_DIRECTORY: u32 = 0x0001;
    const SYNCHRONIZE: u32 = 0x0010_0000;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
    const FIND_EX_INFO_BASIC: i32 = 1;
    const FIND_EX_SEARCH_NAME_MATCH: i32 = 0;
    const FIND_FIRST_EX_LARGE_FETCH: u32 = 2;
    const FILE_DIRECTORY_INFORMATION_CLASS: i32 = 1;
    const STATUS_NO_MORE_FILES: i32 = 0x8000_0006u32 as i32;
    const OBJ_CASE_INSENSITIVE: u32 = 0x0000_0040;
    const FILE_DIRECTORY_FILE: u32 = 0x0000_0001;
    const FILE_SYNCHRONOUS_IO_NONALERT: u32 = 0x0000_0020;
    const FILE_OPEN_FOR_BACKUP_INTENT: u32 = 0x0000_4000;
    const FILE_OPEN_REPARSE_POINT: u32 = 0x0020_0000;
    const DRIVE_FIXED: u32 = 3;
    const DRIVE_REMOVABLE: u32 = 2;
    const DRIVE_REMOTE: u32 = 4;

    #[repr(C)]
    struct FileTime {
        low: u32,
        high: u32,
    }

    #[repr(C)]
    #[allow(dead_code)]
    struct Win32FindDataW {
        file_attributes: u32,
        creation_time: FileTime,
        last_access_time: FileTime,
        last_write_time: FileTime,
        file_size_high: u32,
        file_size_low: u32,
        reserved0: u32,
        reserved1: u32,
        file_name: [u16; 260],
        alternate_file_name: [u16; 14],
    }

    #[repr(C)]
    struct IoStatusBlock {
        #[allow(dead_code)]
        status: usize,
        information: usize,
    }

    #[repr(C)]
    struct UnicodeString {
        length: u16,
        maximum_length: u16,
        buffer: *const u16,
    }

    #[repr(C)]
    struct ObjectAttributes {
        length: u32,
        root_directory: isize,
        object_name: *const UnicodeString,
        attributes: u32,
        security_descriptor: *const std::ffi::c_void,
        security_quality_of_service: *const std::ffi::c_void,
    }

    #[repr(C)]
    struct FileDirectoryInformation {
        next_entry_offset: u32,
        #[allow(dead_code)]
        file_index: u32,
        #[allow(dead_code)]
        creation_time: i64,
        #[allow(dead_code)]
        last_access_time: i64,
        #[allow(dead_code)]
        last_write_time: i64,
        #[allow(dead_code)]
        change_time: i64,
        end_of_file: i64,
        #[allow(dead_code)]
        allocation_size: i64,
        file_attributes: u32,
        file_name_length: u32,
        file_name: [u16; 1],
    }

    #[link(name = "ntdll")]
    extern "system" {
        fn NtOpenFile(
            file_handle: *mut isize,
            desired_access: u32,
            object_attributes: *const ObjectAttributes,
            io_status_block: *mut IoStatusBlock,
            share_access: u32,
            open_options: u32,
        ) -> i32;
        fn NtQueryDirectoryFile(
            file_handle: isize,
            event: isize,
            apc_routine: *const std::ffi::c_void,
            apc_context: *mut std::ffi::c_void,
            io_status_block: *mut IoStatusBlock,
            file_information: *mut std::ffi::c_void,
            length: u32,
            file_information_class: i32,
            return_single_entry: u8,
            file_name: *const std::ffi::c_void,
            restart_scan: u8,
        ) -> i32;
    }

    extern "system" {
        fn CloseHandle(h_object: isize) -> i32;
        fn FindFirstFileExW(
            lp_file_name: *const u16,
            f_info_level_id: i32,
            lp_find_file_data: *mut Win32FindDataW,
            f_search_op: i32,
            lp_search_filter: *const u16,
            dw_additional_flags: u32,
        ) -> isize;
        fn FindNextFileW(h_find_file: isize, lp_find_file_data: *mut Win32FindDataW) -> i32;
        fn FindClose(h_find_file: isize) -> i32;
        fn GetFullPathNameW(
            lp_file_name: *const u16,
            n_buffer_length: u32,
            lp_buffer: *mut u16,
            lp_file_part: *mut *mut u16,
        ) -> u32;
        fn GetLogicalDrives() -> u32;
        fn GetDriveTypeW(lp_root_path_name: *const u16) -> u32;
        fn GetDiskFreeSpaceExW(
            lp_directory_name: *const u16,
            lp_free_bytes_available_to_caller: *mut u64,
            lp_total_number_of_bytes: *mut u64,
            lp_total_number_of_free_bytes: *mut u64,
        ) -> i32;
    }

    struct HandleGuard(isize);
    impl Drop for HandleGuard {
        fn drop(&mut self) {
            if self.0 != INVALID_HANDLE_VALUE && self.0 != 0 {
                unsafe {
                    CloseHandle(self.0);
                }
            }
        }
    }

    thread_local! {
        // Reuse a 256 KiB aligned buffer so large directories need fewer kernel calls.
        static NT_DIR_BUF: RefCell<Vec<u64>> = RefCell::new(vec![0u64; 32_768]);
    }

    pub fn to_wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }

    pub fn root_to_extended_wide(path: &Path) -> Vec<u16> {
        let mut src: Vec<u16> = path.as_os_str().encode_wide().collect();
        src.push(0);
        let mut buf = vec![0u16; 1024];
        let len = unsafe {
            GetFullPathNameW(
                src.as_ptr(),
                buf.len() as u32,
                buf.as_mut_ptr(),
                std::ptr::null_mut(),
            )
        } as usize;
        let full: &[u16] = if len > 0 && len < buf.len() {
            &buf[..len]
        } else {
            &src[..src.len().saturating_sub(1)]
        };

        let mut out = Vec::with_capacity(full.len() + 12);
        let has_ext = full.len() >= 4
            && full[0] == b'\\' as u16
            && full[1] == b'\\' as u16
            && full[2] == b'?' as u16
            && full[3] == b'\\' as u16;
        if has_ext {
            out.extend_from_slice(full);
        } else if full.len() >= 2 && full[0] == b'\\' as u16 && full[1] == b'\\' as u16 {
            out.extend_from_slice(&[
                b'\\' as u16,
                b'\\' as u16,
                b'?' as u16,
                b'\\' as u16,
                b'U' as u16,
                b'N' as u16,
                b'C' as u16,
                b'\\' as u16,
            ]);
            out.extend_from_slice(&full[2..]);
        } else {
            out.extend_from_slice(&[b'\\' as u16, b'\\' as u16, b'?' as u16, b'\\' as u16]);
            out.extend_from_slice(full);
        }
        for u in &mut out {
            if *u == b'/' as u16 {
                *u = b'\\' as u16;
            }
        }
        if out.last().copied() != Some(b'\\' as u16) {
            out.push(b'\\' as u16);
        }
        out
    }

    pub fn list_drives() -> Vec<super::DriveInfo> {
        let mask = unsafe { GetLogicalDrives() };
        let mut drives = Vec::new();
        for idx in 0..26u8 {
            if (mask & (1 << idx)) == 0 {
                continue;
            }
            let letter = (b'A' + idx) as char;
            let root = format!("{letter}:\\");
            let wide = to_wide(&root);
            let dtype = unsafe { GetDriveTypeW(wide.as_ptr()) };
            if dtype != DRIVE_FIXED && dtype != DRIVE_REMOVABLE && dtype != DRIVE_REMOTE {
                continue;
            }
            let mut avail = 0u64;
            let mut total = 0u64;
            let mut free = 0u64;
            let ok = unsafe {
                GetDiskFreeSpaceExW(wide.as_ptr(), &mut avail, &mut total, &mut free)
            };
            if ok == 0 || total == 0 {
                continue;
            }
            drives.push(super::DriveInfo {
                root,
                total_bytes: total,
                free_bytes: free,
            });
        }
        drives
    }

    #[inline]
    fn is_dot_or_dotdot(slice: &[u16]) -> bool {
        (slice.len() == 1 && slice[0] == 46)
            || (slice.len() == 2 && slice[0] == 46 && slice[1] == 46)
    }

    struct NtDirEntries {
        names_utf8: String,
        files: Vec<RawFile>,
        dirs: Vec<(u32, u16, Vec<u16>)>,
        first_suffix: [u16; 260],
        first_len: usize,
        has_trailing_slash: bool,
        skipped: u64,
        bytes: u64,
    }

    fn enum_dir_handle_nt_paths(handle: isize, dir_nt_wide: &[u16], counters: &ScanCounters) -> Result<NtDirEntries, ()> {
        let base_len = dir_nt_wide.len();
        let has_trailing_slash = dir_nt_wide.last().copied() == Some(b'\\' as u16);
        let extra = usize::from(!has_trailing_slash);
        let mut out = NtDirEntries {
            names_utf8: String::new(),
            files: Vec::new(),
            dirs: Vec::new(),
            first_suffix: [0u16; 260],
            first_len: 0,
            has_trailing_slash,
            skipped: 0,
            bytes: 0,
        };
        let mut failed_first = false;

        NT_DIR_BUF.with(|cell| {
            let mut buf = cell.borrow_mut();
            let buf_bytes = buf.len() * std::mem::size_of::<u64>();
            let buf_ptr = buf.as_mut_ptr() as *mut u8;
            let mut query_bytes = buf_bytes.min(32 * 1024);
            let mut first_call = true;
            let mut reported_files = 0;
            let mut reported_bytes = 0;

            loop {
                if counters.is_cancelled() { break; }
                let mut iosb = IoStatusBlock {
                    status: 0,
                    information: 0,
                };
                let status = unsafe {
                    NtQueryDirectoryFile(
                        handle,
                        0,
                        std::ptr::null(),
                        std::ptr::null_mut(),
                        &mut iosb,
                        buf_ptr as *mut std::ffi::c_void,
                        query_bytes as u32,
                        FILE_DIRECTORY_INFORMATION_CLASS,
                        0,
                        std::ptr::null(),
                        if first_call { 1 } else { 0 },
                    )
                };

                if status == STATUS_NO_MORE_FILES {
                    break;
                }
                if status < 0 {
                    if first_call {
                        failed_first = true;
                    }
                    break;
                }
                first_call = false;
                if iosb.information == 0 {
                    break;
                }
                // Small directories avoid large kernel buffers; grow for dense listings.
                if iosb.information >= query_bytes / 2 {
                    query_bytes = buf_bytes;
                }

                let mut off = 0usize;
                loop {
                    if off + 64 > iosb.information {
                        break;
                    }
                    let info = unsafe { &*(buf_ptr.add(off) as *const FileDirectoryInformation) };
                    let name_chars = (info.file_name_length as usize) / 2;
                    let name_ptr = std::ptr::addr_of!(info.file_name) as *const u16;
                    let name_end = (name_ptr as usize)
                        .saturating_sub(buf_ptr as usize)
                        .saturating_add(name_chars * 2);
                    if name_end > iosb.information {
                        break;
                    }
                    let name_u16 = unsafe { std::slice::from_raw_parts(name_ptr, name_chars) };

                    if !is_dot_or_dotdot(name_u16) {
                        if (info.file_attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                            out.skipped += 1;
                        } else {
                            let (utf8_off, utf8_len) =
                                push_u16_to_string(&mut out.names_utf8, name_u16);
                            if (info.file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                                if out.dirs.is_empty() && name_chars <= out.first_suffix.len() {
                                    out.first_suffix[..name_chars].copy_from_slice(name_u16);
                                    out.first_len = name_chars;
                                    out.dirs.push((utf8_off, utf8_len, Vec::new()));
                                } else {
                                    let mut child_nt =
                                        Vec::with_capacity(base_len + extra + name_chars);
                                    child_nt.extend_from_slice(dir_nt_wide);
                                    if !has_trailing_slash {
                                        child_nt.push(b'\\' as u16);
                                    }
                                    child_nt.extend_from_slice(name_u16);
                                    out.dirs.push((utf8_off, utf8_len, child_nt));
                                }
                            } else {
                                let size = info.end_of_file.max(0) as u64;
                                out.bytes += size;
                                out.files.push(RawFile {
                                    name_off: utf8_off,
                                    name_len: utf8_len,
                                    size,
                                });
                            }
                        }
                    }

                    if info.next_entry_offset == 0 {
                        break;
                    }
                    off += info.next_entry_offset as usize;
                }
                if out.files.len() - reported_files >= 512 {
                    counters.record_files(out.files.len() - reported_files, out.bytes - reported_bytes);
                    reported_files = out.files.len();
                    reported_bytes = out.bytes;
                }
            }
            counters.record_files(out.files.len() - reported_files, out.bytes - reported_bytes);
        });

        if failed_first {
            Err(())
        } else {
            Ok(out)
        }
    }

    #[inline]
    fn nt_open_dir_handle(nt_wide: &[u16]) -> Option<HandleGuard> {
        let byte_len = (nt_wide.len() * 2).min(u16::MAX as usize) as u16;
        let uni = UnicodeString {
            length: byte_len,
            maximum_length: byte_len,
            buffer: nt_wide.as_ptr(),
        };
        let oa = ObjectAttributes {
            length: std::mem::size_of::<ObjectAttributes>() as u32,
            root_directory: 0,
            object_name: &uni,
            attributes: OBJ_CASE_INSENSITIVE,
            security_descriptor: std::ptr::null(),
            security_quality_of_service: std::ptr::null(),
        };
        let mut handle: isize = 0;
        let mut iosb = IoStatusBlock {
            status: 0,
            information: 0,
        };
        let status = unsafe {
            NtOpenFile(
                &mut handle,
                FILE_LIST_DIRECTORY | SYNCHRONIZE,
                &oa,
                &mut iosb,
                FILE_SHARE_ALL,
                FILE_DIRECTORY_FILE
                    | FILE_SYNCHRONOUS_IO_NONALERT
                    | FILE_OPEN_FOR_BACKUP_INTENT
                    | FILE_OPEN_REPARSE_POINT,
            )
        };
        if status < 0 || handle == 0 || handle == INVALID_HANDLE_VALUE {
            None
        } else {
            Some(HandleGuard(handle))
        }
    }

    fn wide_to_nt_path(wide_ext: &[u16]) -> Option<Vec<u16>> {
        if wide_ext.len() < 6
            || wide_ext[0] != b'\\' as u16
            || wide_ext[1] != b'\\' as u16
            || wide_ext[2] != b'?' as u16
            || wide_ext[3] != b'\\' as u16
        {
            return None;
        }
        let mut nt = wide_ext.to_vec();
        nt[1] = b'?' as u16;
        let is_drive_root = nt.len() == 7 && nt[5] == b':' as u16 && nt[6] == b'\\' as u16;
        if !is_drive_root && nt.last().copied() == Some(b'\\' as u16) {
            nt.pop();
        }
        Some(nt)
    }

    fn finish_nt_dir(
        mut dir_nt_wide: Vec<u16>,
        mut entries: NtDirEntries,
        name_off: u32,
        name_len: u16,
        counters: &ScanCounters,
    ) -> RawDirTree {
        if let Some((_, _, first)) = entries.dirs.first_mut() {
            if entries.first_len > 0 {
                let mut f = std::mem::take(&mut dir_nt_wide);
                if !entries.has_trailing_slash {
                    f.push(b'\\' as u16);
                }
                f.extend_from_slice(&entries.first_suffix[..entries.first_len]);
                *first = f;
            }
        } else {
            drop(dir_nt_wide);
        }

        counters.dirs.fetch_add(1, Ordering::Relaxed);

        let subdirs: Vec<RawDirTree> = if entries.dirs.len() > 1 {
            entries
                .dirs
                .into_par_iter()
                .map(|(off, len, sub_nt)| scan_dir_nt_path(sub_nt, off, len, counters))
                .collect()
        } else {
            entries
                .dirs
                .into_iter()
                .map(|(off, len, sub_nt)| scan_dir_nt_path(sub_nt, off, len, counters))
                .collect()
        };

        let size = entries.bytes + subdirs.iter().map(|d| d.size).sum::<u64>();
        let count = subdirs.len() + entries.files.len();
        let sorted_children = if count >= 64 && count <= u32::MAX as usize {
            let mut children: Vec<u32> = (0..count as u32).collect();
            let key = |&index: &u32| {
                let index = index as usize;
                std::cmp::Reverse(if index < subdirs.len() {
                    subdirs[index].size
                } else {
                    entries.files[index - subdirs.len()].size
                })
            };
            if count >= 8192 {
                children.par_sort_unstable_by_key(key);
            } else {
                children.sort_unstable_by_key(key);
            }
            children
        } else {
            Vec::new()
        };

        RawDirTree {
            name_off,
            name_len,
            dir_names: entries.names_utf8,
            files: entries.files,
            subdirs,
            skipped: entries.skipped,
            size,
            sorted_children,
        }
    }

    fn scan_dir_nt_path(
        dir_nt_wide: Vec<u16>,
        name_off: u32,
        name_len: u16,
        counters: &ScanCounters,
    ) -> RawDirTree {
        if counters.is_cancelled() {
            return RawDirTree::empty(name_off, name_len, 0);
        }
        super::disk_limiter().throttle(32 * 1024);

        let Some(guard) = nt_open_dir_handle(&dir_nt_wide) else {
            return RawDirTree::empty(name_off, name_len, 1);
        };
        let entries_res = enum_dir_handle_nt_paths(guard.0, &dir_nt_wide, counters);
        drop(guard);
        let Ok(entries) = entries_res else {
            return RawDirTree::empty(name_off, name_len, 1);
        };

        finish_nt_dir(dir_nt_wide, entries, name_off, name_len, counters)
    }

    fn scan_dir_win32_fallback(
        mut dir_wide_slash: Vec<u16>,
        name_off: u32,
        name_len: u16,
        counters: &ScanCounters,
    ) -> RawDirTree {
        if counters.is_cancelled() {
            return RawDirTree::empty(name_off, name_len, 0);
        }
        super::disk_limiter().throttle(32 * 1024);

        let base_len = dir_wide_slash.len();
        dir_wide_slash.push(b'*' as u16);
        dir_wide_slash.push(0);

        let mut data = std::mem::MaybeUninit::<Win32FindDataW>::uninit();
        let handle = unsafe {
            FindFirstFileExW(
                dir_wide_slash.as_ptr(),
                FIND_EX_INFO_BASIC,
                data.as_mut_ptr(),
                FIND_EX_SEARCH_NAME_MATCH,
                std::ptr::null(),
                FIND_FIRST_EX_LARGE_FETCH,
            )
        };
        dir_wide_slash.truncate(base_len);

        if handle == INVALID_HANDLE_VALUE {
            return RawDirTree::empty(name_off, name_len, 1);
        }

        let mut dir_names = String::new();
        let mut files = Vec::new();
        let mut dir_entries: Vec<(u32, u16, Vec<u16>)> = Vec::new();
        let mut skipped = 0u64;
        let mut dir_bytes = 0u64;
        let mut first_suffix = [0u16; 260];
        let mut first_len = 0usize;

        let mut reported_files = 0;
        let mut reported_bytes = 0;
        loop {
            if counters.is_cancelled() { break; }
            let fd = unsafe { data.assume_init_ref() };
            let mut len = 0usize;
            while len < fd.file_name.len() && fd.file_name[len] != 0 {
                len += 1;
            }
            let name_u16 = &fd.file_name[..len];

            if !is_dot_or_dotdot(name_u16) {
                if (fd.file_attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                    skipped += 1;
                } else {
                    let (n_off, n_len) = push_u16_to_string(&mut dir_names, name_u16);
                    if (fd.file_attributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                        if dir_entries.is_empty() && len <= first_suffix.len() {
                            first_suffix[..len].copy_from_slice(name_u16);
                            first_len = len;
                            dir_entries.push((n_off, n_len, Vec::new()));
                        } else {
                            let mut child_wide = Vec::with_capacity(base_len + len + 1);
                            child_wide.extend_from_slice(&dir_wide_slash);
                            child_wide.extend_from_slice(name_u16);
                            child_wide.push(b'\\' as u16);
                            dir_entries.push((n_off, n_len, child_wide));
                        }
                    } else {
                        let size = ((fd.file_size_high as u64) << 32) | (fd.file_size_low as u64);
                        dir_bytes += size;
                        files.push(RawFile {
                            name_off: n_off,
                            name_len: n_len,
                            size,
                        });
                    }
                }
            }

            if files.len() - reported_files >= 256 {
                counters.record_files(files.len() - reported_files, dir_bytes - reported_bytes);
                reported_files = files.len();
                reported_bytes = dir_bytes;
            }
            if unsafe { FindNextFileW(handle, data.as_mut_ptr()) } == 0 {
                break;
            }
        }
        unsafe {
            FindClose(handle);
        }
        if let Some((_, _, first)) = dir_entries.first_mut() {
            if first_len > 0 {
                *first = std::mem::take(&mut dir_wide_slash);
                first.extend_from_slice(&first_suffix[..first_len]);
                first.push(b'\\' as u16);
            }
        }

        counters.dirs.fetch_add(1, Ordering::Relaxed);
        counters.record_files(files.len() - reported_files, dir_bytes - reported_bytes);

        let subdirs: Vec<RawDirTree> = if dir_entries.len() > 1 {
            dir_entries
                .into_par_iter()
                .map(|(off, len, sub_wide)| scan_dir_win32_fallback(sub_wide, off, len, counters))
                .collect()
        } else {
            dir_entries
                .into_iter()
                .map(|(off, len, sub_wide)| scan_dir_win32_fallback(sub_wide, off, len, counters))
                .collect()
        };

        let size = dir_bytes + subdirs.iter().map(|d| d.size).sum::<u64>();
        let count = subdirs.len() + files.len();
        let sorted_children = if count >= 64 && count <= u32::MAX as usize {
            let mut children: Vec<u32> = (0..count as u32).collect();
            let key = |&index: &u32| {
                let index = index as usize;
                std::cmp::Reverse(if index < subdirs.len() {
                    subdirs[index].size
                } else {
                    files[index - subdirs.len()].size
                })
            };
            if count >= 8192 {
                children.par_sort_unstable_by_key(key);
            } else {
                children.sort_unstable_by_key(key);
            }
            children
        } else {
            Vec::new()
        };

        RawDirTree {
            name_off,
            name_len,
            dir_names,
            files,
            subdirs,
            skipped,
            size,
            sorted_children,
        }
    }

    pub fn scan_tree(root: &Path, counters: &ScanCounters) -> RawDirTree {
        let wide_root = root_to_extended_wide(root);
        if counters.is_cancelled() {
            return RawDirTree::empty(0, 0, 0);
        }
        super::disk_limiter().throttle(32 * 1024);

        if let Some(nt_root) = wide_to_nt_path(&wide_root) {
            if let Some(guard) = nt_open_dir_handle(&nt_root) {
                let entries_res = enum_dir_handle_nt_paths(guard.0, &nt_root, counters);
                drop(guard);
                if let Ok(entries) = entries_res {
                    return finish_nt_dir(nt_root, entries, 0, 0, counters);
                }
            }
        }

        scan_dir_win32_fallback(wide_root, 0, 0, counters)
    }
}

#[cfg(windows)]
mod ntfs_mft {
    use rayon::prelude::ParallelSliceMut;
    use super::{win_fast::to_wide, FsNode, ScanCounters, NO_PARENT};
    use std::path::Path;
    use std::sync::atomic::Ordering;
    use std::sync::mpsc;
    use std::time::Instant;

    const INVALID_HANDLE_VALUE: isize = -1;
    const GENERIC_READ: u32 = 0x8000_0000;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const OPEN_EXISTING: u32 = 3;
    const FILE_FLAG_SEQUENTIAL_SCAN: u32 = 0x0800_0000;
    const FILE_BEGIN: u32 = 0;
    const FSCTL_GET_NTFS_VOLUME_DATA: u32 = 0x0009_0064;
    const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x0400;

    #[repr(C)]
    #[allow(dead_code)]
    struct NtfsVolumeDataBuffer {
        volume_serial_number: i64,
        number_sectors: i64,
        total_clusters: i64,
        free_clusters: i64,
        total_reserved: i64,
        bytes_per_sector: u32,
        bytes_per_cluster: u32,
        bytes_per_file_record_segment: u32,
        clusters_per_file_record_segment: u32,
        mft_valid_data_length: i64,
        mft_start_lcn: i64,
        mft2_start_lcn: i64,
        mft_zone_start: i64,
        mft_zone_end: i64,
    }

    extern "system" {
        fn GetVolumeInformationW(
            lp_root_path_name: *const u16,
            lp_volume_name_buffer: *mut u16,
            n_volume_name_size: u32,
            lp_volume_serial_number: *mut u32,
            lp_maximum_component_length: *mut u32,
            lp_file_system_flags: *mut u32,
            lp_file_system_name_buffer: *mut u16,
            n_file_system_name_size: u32,
        ) -> i32;
        fn CreateFileW(
            lp_file_name: *const u16,
            dw_desired_access: u32,
            dw_share_mode: u32,
            lp_security_attributes: *const std::ffi::c_void,
            dw_creation_disposition: u32,
            dw_flags_and_attributes: u32,
            h_template_file: isize,
        ) -> isize;
        fn DeviceIoControl(
            h_device: isize,
            dw_io_control_code: u32,
            lp_in_buffer: *const std::ffi::c_void,
            n_in_buffer_size: u32,
            lp_out_buffer: *mut std::ffi::c_void,
            n_out_buffer_size: u32,
            lp_bytes_returned: *mut u32,
            lp_overlapped: *mut std::ffi::c_void,
        ) -> i32;
        fn SetFilePointerEx(
            h_file: isize,
            li_distance_to_move: i64,
            lp_new_file_pointer: *mut i64,
            dw_move_method: u32,
        ) -> i32;
        fn ReadFile(
            h_file: isize,
            lp_buffer: *mut u8,
            n_number_of_bytes_to_read: u32,
            lp_number_of_bytes_read: *mut u32,
            lp_overlapped: *mut std::ffi::c_void,
        ) -> i32;
        fn CloseHandle(h_object: isize) -> i32;
    }

    struct VolumeHandle(isize);
    impl Drop for VolumeHandle {
        fn drop(&mut self) {
            if self.0 != INVALID_HANDLE_VALUE && self.0 != 0 {
                unsafe {
                    CloseHandle(self.0);
                }
            }
        }
    }

    #[inline]
    fn u16_le(b: &[u8], off: usize) -> u16 {
        u16::from_le_bytes([b[off], b[off + 1]])
    }

    #[inline]
    fn u32_le(b: &[u8], off: usize) -> u32 {
        u32::from_le_bytes([b[off], b[off + 1], b[off + 2], b[off + 3]])
    }

    #[inline]
    fn u64_le(b: &[u8], off: usize) -> u64 {
        u64::from_le_bytes([
            b[off],
            b[off + 1],
            b[off + 2],
            b[off + 3],
            b[off + 4],
            b[off + 5],
            b[off + 6],
            b[off + 7],
        ])
    }

    #[inline]
    fn push_le_u16_to_string(dst: &mut String, slice: &[u8], chars: usize) -> (u32, u16) {
        let off = dst.len().min(u32::MAX as usize) as u32;
        let byte_len = chars * 2;
        let bytes_slice = &slice[..byte_len];
        if bytes_slice.chunks_exact(2).all(|c| c[1] == 0 && c[0] < 0x80) {
            let vec = unsafe { dst.as_mut_vec() };
            vec.reserve(chars);
            for c in bytes_slice.chunks_exact(2) {
                vec.push(c[0]);
            }
        } else {
            let iter = bytes_slice
                .chunks_exact(2)
                .map(|c| u16::from_le_bytes([c[0], c[1]]));
            for ch in std::char::decode_utf16(iter) {
                dst.push(ch.unwrap_or(char::REPLACEMENT_CHARACTER));
            }
        }
        let len = (dst.len().saturating_sub(off as usize)).min(u16::MAX as usize) as u16;
        (off, len)
    }

    #[inline]
    fn apply_usa_fixup(rec: &mut [u8], sector_size: usize) -> bool {
        if rec.len() < 48 || &rec[0..4] != b"FILE" || sector_size < 512 {
            return false;
        }
        let usa_off = u16_le(rec, 4) as usize;
        let usa_cnt = u16_le(rec, 6) as usize;
        if usa_cnt < 2 || usa_off + usa_cnt * 2 > rec.len() {
            return false;
        }
        let usn = u16_le(rec, usa_off);
        let sectors = usa_cnt - 1;
        if sectors * sector_size > rec.len() {
            return false;
        }
        for s in 0..sectors {
            let end_off = (s + 1) * sector_size - 2;
            if u16_le(rec, end_off) != usn {
                return false;
            }
            let fix_off = usa_off + 2 + s * 2;
            rec[end_off] = rec[fix_off];
            rec[end_off + 1] = rec[fix_off + 1];
        }
        true
    }

    fn decode_data_runs(runs: &[u8]) -> Option<Vec<(u64, u64)>> {
        let mut out = Vec::new();
        let mut idx = 0usize;
        let mut cur_lcn: i64 = 0;
        while idx < runs.len() {
            let header = runs[idx];
            idx += 1;
            if header == 0 {
                break;
            }
            let len_bytes = (header & 0x0F) as usize;
            let off_bytes = ((header >> 4) & 0x0F) as usize;
            if len_bytes == 0 || len_bytes > 8 || off_bytes > 8 || idx + len_bytes + off_bytes > runs.len() {
                return None;
            }
            let mut len_val = 0u64;
            for i in 0..len_bytes {
                len_val |= (runs[idx + i] as u64) << (i * 8);
            }
            idx += len_bytes;

            if off_bytes > 0 {
                let mut rel = 0i64;
                for i in 0..off_bytes {
                    rel |= (runs[idx + i] as i64) << (i * 8);
                }
                let shift = 64 - off_bytes * 8;
                if shift > 0 {
                    rel = (rel << shift) >> shift;
                }
                cur_lcn = cur_lcn.checked_add(rel)?;
                if cur_lcn < 0 {
                    return None;
                }
                out.push((cur_lcn as u64, len_val));
            }
            idx += off_bytes;
        }
        Some(out)
    }

    fn read_exact_at(handle: isize, offset: u64, buf: &mut [u8]) -> bool {
        let mut new_pos = 0i64;
        let ok_seek = unsafe { SetFilePointerEx(handle, offset as i64, &mut new_pos, FILE_BEGIN) };
        if ok_seek == 0 {
            return false;
        }
        let mut done = 0usize;
        while done < buf.len() {
            let mut read = 0u32;
            let to_read = (buf.len() - done).min(u32::MAX as usize) as u32;
            let ok = unsafe {
                ReadFile(
                    handle,
                    buf[done..].as_mut_ptr(),
                    to_read,
                    &mut read,
                    std::ptr::null_mut(),
                )
            };
            if ok == 0 || read == 0 {
                return false;
            }
            done += read as usize;
        }
        true
    }

    fn read_aligned_range(
        handle: isize,
        disk_off: u64,
        out: &mut [u8],
        sector_size: usize,
        scratch: &mut Vec<u8>,
    ) -> bool {
        let sec = sector_size as u64;
        let aligned_off = (disk_off / sec) * sec;
        let lead = (disk_off - aligned_off) as usize;
        let aligned_len = ((lead + out.len() + sector_size - 1) / sector_size) * sector_size;
        if scratch.len() < aligned_len {
            scratch.resize(aligned_len, 0);
        }
        if !read_exact_at(handle, aligned_off, &mut scratch[..aligned_len]) {
            return false;
        }
        out.copy_from_slice(&scratch[lead..lead + out.len()]);
        true
    }

    fn read_virtual_from_runs(
        handle: isize,
        runs: &[(u64, u64)],
        cluster_size: usize,
        sector_size: usize,
        mut v_off: u64,
        out: &mut [u8],
        scratch: &mut Vec<u8>,
    ) -> bool {
        let mut cursor = 0usize;
        let mut run_v_start = 0u64;
        for &(lcn, clusters) in runs {
            let run_bytes = clusters.saturating_mul(cluster_size as u64);
            let run_v_end = run_v_start.saturating_add(run_bytes);
            if v_off >= run_v_start && v_off < run_v_end {
                let in_run = v_off - run_v_start;
                let avail = (run_bytes - in_run) as usize;
                let take = avail.min(out.len() - cursor);
                let disk_off = lcn.saturating_mul(cluster_size as u64).saturating_add(in_run);
                if !read_aligned_range(
                    handle,
                    disk_off,
                    &mut out[cursor..cursor + take],
                    sector_size,
                    scratch,
                ) {
                    return false;
                }
                cursor += take;
                v_off += take as u64;
                if cursor >= out.len() {
                    return true;
                }
            }
            run_v_start = run_v_end;
        }
        cursor >= out.len()
    }

    #[derive(Clone, Copy)]
    struct MftSlot {
        size: u64,
        parent: u32,
        first_child_p1: u32,
        next_sibling_p1: u32,
        child_count: u32,
        name_off: u32,
        name_len: u16,
        name_chunk: u16,
        flags: u8,
    }

    impl MftSlot {
        const EMPTY: Self = Self {
            size: 0,
            parent: 0,
            first_child_p1: 0,
            next_sibling_p1: 0,
            child_count: 0,
            name_off: 0,
            name_len: 0,
            name_chunk: 0,
            flags: 0,
        };
    }

    enum MftParseOutcome {
        Empty,
        SkippedReparse,
        ExtData(u64, u64),
        Entry {
            slot: MftSlot,
            is_dir: bool,
            data_size: u64,
        },
    }

    #[inline]
    fn parse_mft_record_into(
        raw: &mut [u8],
        record_num: u64,
        sector_size: usize,
        name_chunk: u16,
        names_out: &mut String,
    ) -> MftParseOutcome {
        if raw.len() < 48 || &raw[0..4] != b"FILE" {
            return MftParseOutcome::Empty;
        }
        let flags = u16_le(raw, 22);
        if (flags & 0x0001) == 0 {
            return MftParseOutcome::Empty;
        }
        let base_record = u64_le(raw, 32) & 0x0000_FFFF_FFFF_FFFF;
        if base_record == 0 && record_num < 16 && record_num != 5 {
            return MftParseOutcome::Empty;
        }
        if !apply_usa_fixup(raw, sector_size) {
            return MftParseOutcome::Empty;
        }

        let is_dir_flag = (flags & 0x0002) != 0;
        let first_attr = u16_le(raw, 20) as usize;
        if first_attr < 42 || first_attr >= raw.len() {
            return MftParseOutcome::Empty;
        }

        let mut offset = first_attr;
        let mut best_ns: i32 = -1;
        let mut best_abs_off: usize = 0;
        let mut best_chars: usize = 0;
        let mut best_parent: u64 = u64::MAX;
        let mut is_reparse = false;
        let mut is_dir = is_dir_flag;
        let mut data_size = 0u64;
        let mut has_data = false;

        while offset + 8 <= raw.len() {
            let attr_type = u32_le(raw, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            if base_record != 0 {
                if attr_type > 0x80 {
                    break;
                }
            } else if is_dir && attr_type > 0x30 {
                break;
            } else if attr_type > 0x80 {
                break;
            }

            let attr_len = u32_le(raw, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > raw.len() {
                break;
            }

            let form = raw[offset + 8];
            let name_len = raw[offset + 9];

            if attr_type == 0x10 && base_record == 0 && form == 0 && offset + 24 <= raw.len() {
                let val_len = u32_le(raw, offset + 16) as usize;
                let val_off = u16_le(raw, offset + 20) as usize;
                let abs_off = offset + val_off;
                if val_len >= 36 && abs_off + val_len <= offset + attr_len {
                    let std_attrs = u32_le(raw, abs_off + 32);
                    if (std_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 && record_num != 5 {
                        return MftParseOutcome::SkippedReparse;
                    }
                }
            } else if attr_type == 0x30 && base_record == 0 && form == 0 && offset + 24 <= raw.len() {
                let val_len = u32_le(raw, offset + 16) as usize;
                let val_off = u16_le(raw, offset + 20) as usize;
                let abs_off = offset + val_off;
                if val_len >= 66 && abs_off + val_len <= offset + attr_len {
                    let fn_data = &raw[abs_off..abs_off + val_len];
                    let parent_ref = u64_le(fn_data, 0) & 0x0000_FFFF_FFFF_FFFF;
                    let fn_attrs = u32_le(fn_data, 56);
                    let fn_chars = fn_data[64] as usize;
                    let ns = fn_data[65];
                    if (fn_attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0 {
                        is_reparse = true;
                        if record_num != 5 {
                            return MftParseOutcome::SkippedReparse;
                        }
                    }
                    if (fn_attrs & 0x1000_0000) != 0 {
                        is_dir = true;
                    }
                    let rank = match ns {
                        3 => 4,
                        1 => 3,
                        0 => 2,
                        _ => 1,
                    };
                    if rank > best_ns && fn_chars <= 255 && 66 + fn_chars * 2 <= val_len {
                        best_abs_off = abs_off;
                        best_chars = fn_chars;
                        best_parent = parent_ref;
                        best_ns = rank;
                    }
                }
            } else if attr_type == 0x80 && name_len == 0 && !(is_dir && base_record == 0) {
                if form == 0 && offset + 22 <= raw.len() {
                    let vlen = u32_le(raw, offset + 16) as u64;
                    if !has_data || vlen > data_size {
                        data_size = vlen;
                        has_data = true;
                    }
                } else if form == 1 && offset + 56 <= raw.len() {
                    let lowest_vcn = u64_le(raw, offset + 16);
                    if lowest_vcn == 0 {
                        let fsize = u64_le(raw, offset + 48);
                        if !has_data || fsize > data_size {
                            data_size = fsize;
                            has_data = true;
                        }
                    }
                }
            }

            offset += attr_len;
        }

        if base_record != 0 {
            return if has_data {
                MftParseOutcome::ExtData(base_record, data_size)
            } else {
                MftParseOutcome::Empty
            };
        }
        if best_ns < 0 {
            return MftParseOutcome::Empty;
        }
        if is_reparse && record_num != 5 {
            return MftParseOutcome::SkippedReparse;
        }

        let (name_off, name_len) = if best_chars > 0 {
            push_le_u16_to_string(names_out, &raw[best_abs_off + 66..], best_chars)
        } else {
            (0, 0)
        };
        let sz = if is_dir { 0 } else { data_size };
        MftParseOutcome::Entry {
            slot: MftSlot {
                size: sz,
                parent: best_parent.min((u32::MAX - 1) as u64) as u32,
                first_child_p1: 0,
                next_sibling_p1: 0,
                child_count: 0,
                name_off,
                name_len,
                name_chunk,
                flags: 1 | if is_dir { 2 } else { 0 },
            },
            is_dir,
            data_size: sz,
        }
    }

    fn is_ntfs_drive_root(root: &Path) -> Option<char> {
        let s = root.to_string_lossy();
        let bytes = s.as_bytes();
        if bytes.len() < 2 || bytes[1] != b':' {
            return None;
        }
        let rest = s[2..].trim_matches('\\');
        if !rest.is_empty() {
            return None;
        }
        let letter = (bytes[0] as char).to_ascii_uppercase();
        let root_str = format!("{letter}:\\");
        let wide_root = to_wide(&root_str);
        let mut fs_name = [0u16; 32];
        let ok = unsafe {
            GetVolumeInformationW(
                wide_root.as_ptr(),
                std::ptr::null_mut(),
                0,
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                fs_name.as_mut_ptr(),
                fs_name.len() as u32,
            )
        };
        if ok == 0 {
            return None;
        }
        let len = fs_name.iter().position(|&c| c == 0).unwrap_or(fs_name.len());
        let fs_str = String::from_utf16_lossy(&fs_name[..len]);
        if fs_str.eq_ignore_ascii_case("NTFS") {
            Some(letter)
        } else {
            None
        }
    }

    fn extract_mft_runs_and_bitmap(
        handle_raw: isize,
        rec0_buf: &mut [u8],
        sector_size: usize,
        cluster_size: usize,
        rec_size: usize,
        scratch: &mut Vec<u8>,
    ) -> Option<(Vec<(u64, u64)>, Option<Vec<u8>>)> {
        if !apply_usa_fixup(rec0_buf, sector_size) {
            return None;
        }
        let mut data_segments: Vec<(u64, Vec<(u64, u64)>)> = Vec::new();
        let mut attr_list_bytes: Option<Vec<u8>> = None;
        let mut attr_list_runs: Option<(Vec<(u64, u64)>, usize)> = None;
        let mut bitmap_bytes: Option<Vec<u8>> = None;
        let mut bitmap_runs: Option<(Vec<(u64, u64)>, usize)> = None;

        let mut offset = u16_le(rec0_buf, 20) as usize;
        while offset + 8 <= rec0_buf.len() {
            let attr_type = u32_le(rec0_buf, offset);
            if attr_type == 0xFFFF_FFFF {
                break;
            }
            let attr_len = u32_le(rec0_buf, offset + 4) as usize;
            if attr_len < 16 || offset + attr_len > rec0_buf.len() {
                break;
            }
            let form = rec0_buf[offset + 8];
            let name_len = rec0_buf[offset + 9];

            if attr_type == 0x80 && form == 1 && name_len == 0 && attr_len >= 56 {
                let lowest_vcn = u64_le(rec0_buf, offset + 16);
                let pairs_off = u16_le(rec0_buf, offset + 32) as usize;
                if pairs_off < attr_len {
                    if let Some(runs) = decode_data_runs(&rec0_buf[offset + pairs_off..offset + attr_len]) {
                        data_segments.push((lowest_vcn, runs));
                    }
                }
            } else if attr_type == 0x20 && name_len == 0 {
                if form == 0 && offset + 24 <= rec0_buf.len() {
                    let vlen = u32_le(rec0_buf, offset + 16) as usize;
                    let voff = u16_le(rec0_buf, offset + 20) as usize;
                    if offset + voff + vlen <= offset + attr_len {
                        attr_list_bytes = Some(rec0_buf[offset + voff..offset + voff + vlen].to_vec());
                    }
                } else if form == 1 && attr_len >= 56 {
                    let real_size = u64_le(rec0_buf, offset + 48) as usize;
                    let pairs_off = u16_le(rec0_buf, offset + 32) as usize;
                    if pairs_off < attr_len && real_size <= 2 * 1024 * 1024 {
                        if let Some(runs) = decode_data_runs(&rec0_buf[offset + pairs_off..offset + attr_len]) {
                            attr_list_runs = Some((runs, real_size));
                        }
                    }
                }
            } else if attr_type == 0xB0 && name_len == 0 {
                if form == 0 && offset + 24 <= rec0_buf.len() {
                    let vlen = u32_le(rec0_buf, offset + 16) as usize;
                    let voff = u16_le(rec0_buf, offset + 20) as usize;
                    if offset + voff + vlen <= offset + attr_len {
                        bitmap_bytes = Some(rec0_buf[offset + voff..offset + voff + vlen].to_vec());
                    }
                } else if form == 1 && attr_len >= 56 {
                    let real_size = u64_le(rec0_buf, offset + 48) as usize;
                    let pairs_off = u16_le(rec0_buf, offset + 32) as usize;
                    if pairs_off < attr_len && real_size > 0 && real_size <= 32 * 1024 * 1024 {
                        if let Some(runs) = decode_data_runs(&rec0_buf[offset + pairs_off..offset + attr_len]) {
                            bitmap_runs = Some((runs, real_size));
                        }
                    }
                }
            }
            offset += attr_len;
        }

        if let Some((al_runs, al_len)) = attr_list_runs {
            if attr_list_bytes.is_none() && al_len > 0 {
                let mut buf = vec![0u8; al_len];
                if read_virtual_from_runs(handle_raw, &al_runs, cluster_size, sector_size, 0, &mut buf, scratch) {
                    attr_list_bytes = Some(buf);
                } else {
                    return None;
                }
            }
        }

        if let Some(al) = attr_list_bytes {
            if data_segments.is_empty() {
                return None;
            }
            let base_runs = data_segments[0].1.clone();
            let mut ext_recs: Vec<u64> = Vec::new();
            let mut al_off = 0usize;
            while al_off + 26 <= al.len() {
                let a_type = u32_le(&al, al_off);
                let rec_len = u16_le(&al, al_off + 4) as usize;
                let a_name_len = al[al_off + 6];
                if rec_len < 26 || al_off + rec_len > al.len() {
                    break;
                }
                if (a_type == 0x80 || a_type == 0xB0) && a_name_len == 0 {
                    let seg_rec = u64_le(&al, al_off + 16) & 0x0000_FFFF_FFFF_FFFF;
                    if seg_rec != 0 && !ext_recs.contains(&seg_rec) {
                        ext_recs.push(seg_rec);
                    }
                }
                al_off += rec_len;
            }
            let mut ext_buf = vec![0u8; rec_size];
            for ext_rec in ext_recs {
                let v_off = ext_rec.checked_mul(rec_size as u64)?;
                if !read_virtual_from_runs(
                    handle_raw,
                    &base_runs,
                    cluster_size,
                    sector_size,
                    v_off,
                    &mut ext_buf,
                    scratch,
                ) {
                    return None;
                }
                if !apply_usa_fixup(&mut ext_buf, sector_size) {
                    return None;
                }
                let mut e_off = u16_le(&ext_buf, 20) as usize;
                while e_off + 8 <= ext_buf.len() {
                    let e_type = u32_le(&ext_buf, e_off);
                    if e_type == 0xFFFF_FFFF {
                        break;
                    }
                    let e_len = u32_le(&ext_buf, e_off + 4) as usize;
                    if e_len < 16 || e_off + e_len > ext_buf.len() {
                        break;
                    }
                    let form = ext_buf[e_off + 8];
                    let name_len = ext_buf[e_off + 9];
                    if e_type == 0x80 && form == 1 && name_len == 0 && e_len >= 56 {
                        let lowest_vcn = u64_le(&ext_buf, e_off + 16);
                        let pairs_off = u16_le(&ext_buf, e_off + 32) as usize;
                        if pairs_off < e_len {
                            if let Some(runs) = decode_data_runs(&ext_buf[e_off + pairs_off..e_off + e_len]) {
                                data_segments.push((lowest_vcn, runs));
                            }
                        }
                    } else if e_type == 0xB0 && name_len == 0 && bitmap_bytes.is_none() && bitmap_runs.is_none() {
                        if form == 0 && e_off + 24 <= ext_buf.len() {
                            let vlen = u32_le(&ext_buf, e_off + 16) as usize;
                            let voff = u16_le(&ext_buf, e_off + 20) as usize;
                            if e_off + voff + vlen <= e_off + e_len {
                                bitmap_bytes = Some(ext_buf[e_off + voff..e_off + voff + vlen].to_vec());
                            }
                        } else if form == 1 && e_len >= 56 {
                            let real_size = u64_le(&ext_buf, e_off + 48) as usize;
                            let pairs_off = u16_le(&ext_buf, e_off + 32) as usize;
                            if pairs_off < e_len && real_size > 0 && real_size <= 32 * 1024 * 1024 {
                                if let Some(runs) = decode_data_runs(&ext_buf[e_off + pairs_off..e_off + e_len]) {
                                    bitmap_runs = Some((runs, real_size));
                                }
                            }
                        }
                    }
                    e_off += e_len;
                }
            }
        }

        if data_segments.is_empty() {
            return None;
        }
        data_segments.sort_unstable_by_key(|(vcn, _)| *vcn);
        data_segments.dedup_by_key(|(vcn, _)| *vcn);
        let mut flat_runs = Vec::new();
        for (_, seg) in data_segments {
            flat_runs.extend(seg);
        }

        if bitmap_bytes.is_none() {
            if let Some((b_runs, b_len)) = bitmap_runs {
                let mut b_buf = vec![0u8; b_len];
                if read_virtual_from_runs(handle_raw, &b_runs, cluster_size, sector_size, 0, &mut b_buf, scratch) {
                    bitmap_bytes = Some(b_buf);
                }
            }
        }

        Some((flat_runs, bitmap_bytes))
    }

    #[inline]
    fn chunk_has_any_live_record(bitmap: &[u8], start_rec: u64, count: u64) -> bool {
        if count == 0 {
            return false;
        }
        let first_byte = (start_rec / 8) as usize;
        if first_byte >= bitmap.len() {
            return true;
        }
        let last_rec = start_rec.saturating_add(count - 1);
        let last_byte = ((last_rec / 8) as usize).min(bitmap.len() - 1);
        bitmap[first_byte..=last_byte].iter().any(|&b| b != 0)
    }

    #[derive(Clone, Copy)]
    struct MftReadSpec {
        disk_offset: u64,
        to_read: usize,
        valid_len: usize,
        start_rec: u64,
    }

    struct MftReadJob<'a> {
        spec: MftReadSpec,
        slot_slice: &'a mut [MftSlot],
    }

    pub fn try_scan_ntfs(
        root: &Path,
        root_name: &str,
        counters: &ScanCounters,
    ) -> Option<(Vec<FsNode>, Vec<String>, Vec<u32>, Vec<u32>, u64)> {
        let letter = is_ntfs_drive_root(root)?;
        let vol_path = to_wide(&format!("\\\\.\\{letter}:"));
        let handle_raw = unsafe {
            CreateFileW(
                vol_path.as_ptr(),
                GENERIC_READ,
                FILE_SHARE_ALL,
                std::ptr::null(),
                OPEN_EXISTING,
                FILE_FLAG_SEQUENTIAL_SCAN,
                0,
            )
        };
        if handle_raw == INVALID_HANDLE_VALUE {
            return None;
        }
        let _vol = VolumeHandle(handle_raw);

        let mut vdata = std::mem::MaybeUninit::<NtfsVolumeDataBuffer>::uninit();
        let mut returned = 0u32;
        let ok_ioctl = unsafe {
            DeviceIoControl(
                handle_raw,
                FSCTL_GET_NTFS_VOLUME_DATA,
                std::ptr::null(),
                0,
                vdata.as_mut_ptr() as *mut std::ffi::c_void,
                std::mem::size_of::<NtfsVolumeDataBuffer>() as u32,
                &mut returned,
                std::ptr::null_mut(),
            )
        };
        if ok_ioctl == 0 {
            return None;
        }
        let vd = unsafe { vdata.assume_init() };
        let sector_size = vd.bytes_per_sector as usize;
        let cluster_size = vd.bytes_per_cluster as usize;
        let rec_size = vd.bytes_per_file_record_segment as usize;
        if sector_size < 512
            || cluster_size < sector_size
            || (cluster_size % sector_size) != 0
            || rec_size < 512
            || (cluster_size % rec_size) != 0
            || vd.mft_start_lcn <= 0
            || vd.mft_valid_data_length <= 0
        {
            return None;
        }
        let total_mft_bytes = vd.mft_valid_data_length as u64;
        if (total_mft_bytes % rec_size as u64) != 0 {
            return None;
        }

        let mut scratch = vec![0u8; (cluster_size * 4).max(256 * 1024)];
        let rec0_read_len = cluster_size.max(rec_size);
        let mut rec0_buf = vec![0u8; rec0_read_len];
        let rec0_offset = (vd.mft_start_lcn as u64).checked_mul(cluster_size as u64)?;
        if !read_exact_at(handle_raw, rec0_offset, &mut rec0_buf) {
            return None;
        }

        let (flat_runs, mft_bitmap) = extract_mft_runs_and_bitmap(
            handle_raw,
            &mut rec0_buf[..rec_size],
            sector_size,
            cluster_size,
            rec_size,
            &mut scratch,
        )?;
        drop(scratch);

        let mut runs: Vec<(u64, u64)> = Vec::with_capacity(flat_runs.len());
        for (lcn, clusters) in flat_runs {
            if clusters == 0 {
                continue;
            }
            if let Some(last) = runs.last_mut() {
                if last.0.saturating_add(last.1) == lcn {
                    last.1 = last.1.saturating_add(clusters);
                    continue;
                }
            }
            runs.push((lcn, clusters));
        }

        let target_chunk = if super::ram_limit_mb() < 512 {
            1024 * 1024
        } else {
            8 * 1024 * 1024
        };
        let chunk_max = ((target_chunk / cluster_size.max(1)).max(1)) * cluster_size;
        let sub_block = ((1024 * 1024) / cluster_size.max(1)).max(1) * cluster_size;
        let bm_usable = (chunk_max % rec_size == 0) && (sub_block % rec_size == 0);

        let mut specs: Vec<MftReadSpec> =
            Vec::with_capacity((total_mft_bytes / chunk_max as u64) as usize + 32);
        let mut bytes_processed: u64 = 0;

        for (lcn, clusters) in runs {
            if bytes_processed >= total_mft_bytes {
                break;
            }
            let run_bytes = (clusters * cluster_size as u64).min(total_mft_bytes - bytes_processed);
            let mut run_pos = 0u64;
            let base_disk_off = lcn.saturating_mul(cluster_size as u64);

            if bm_usable {
                if let Some(ref bm) = mft_bitmap {
                    while run_pos < run_bytes {
                        let rem = (run_bytes - run_pos) as usize;
                        let block_len = rem.min(sub_block);
                        let start_rec = bytes_processed / rec_size as u64;
                        let rec_count = (block_len / rec_size) as u64;
                        if chunk_has_any_live_record(bm, start_rec, rec_count) {
                            let mut inner_pos = 0usize;
                            while inner_pos < block_len {
                                let valid_len = (block_len - inner_pos).min(chunk_max);
                                let to_read =
                                    ((valid_len + sector_size - 1) / sector_size) * sector_size;
                                let inner_rec = start_rec + (inner_pos / rec_size) as u64;
                                specs.push(MftReadSpec {
                                    disk_offset: base_disk_off + run_pos + inner_pos as u64,
                                    to_read,
                                    valid_len,
                                    start_rec: inner_rec,
                                });
                                inner_pos += valid_len;
                            }
                        }
                        run_pos += block_len as u64;
                        bytes_processed += block_len as u64;
                    }
                    continue;
                }
            }

            while run_pos < run_bytes {
                let rem = (run_bytes - run_pos) as usize;
                let valid_len = rem.min(chunk_max);
                let to_read = ((valid_len + sector_size - 1) / sector_size) * sector_size;
                let start_rec = bytes_processed / rec_size as u64;
                specs.push(MftReadSpec {
                    disk_offset: base_disk_off + run_pos,
                    to_read,
                    valid_len,
                    start_rec,
                });
                run_pos += valid_len as u64;
                bytes_processed += valid_len as u64;
            }
        }

        // Merge consecutive live bitmap blocks into larger sequential reads.
        let mut coalesced: Vec<MftReadSpec> = Vec::with_capacity(specs.len());
        for spec in specs {
            if let Some(last) = coalesced.last_mut() {
                if last.disk_offset + last.to_read as u64 == spec.disk_offset
                    && last.start_rec + (last.valid_len / rec_size) as u64 == spec.start_rec
                    && last.valid_len == last.to_read
                    && last.to_read + spec.to_read <= chunk_max
                {
                    last.valid_len += spec.valid_len;
                    last.to_read += spec.to_read;
                    continue;
                }
            }
            coalesced.push(spec);
        }
        let specs = coalesced;
        counters.mft_total.store(
            specs.iter().map(|spec| (spec.valid_len / rec_size) as u64).sum(),
            Ordering::Relaxed,
        );
        counters.set_phase(super::ScanPhase::ReadingMft);
        let total_records = (total_mft_bytes / rec_size as u64) as usize;
        let mut slots: Vec<MftSlot> = vec![MftSlot::EMPTY; total_records];

        let num_workers = super::effective_worker_threads(false).clamp(1, 16);
        let buf_count = (num_workers + 2).min((super::ram_limit_mb() as usize * 1024 * 1024 / 8 / chunk_max).max(3));
        let buf_alloc_size = chunk_max + sector_size;

        let mut name_chunks: Vec<String> = Vec::with_capacity(num_workers + 1);
        let mut ext_records: Vec<(u64, u64)> = Vec::new();
        let mut skipped = 0u64;
        let mut valid_nodes_count = 0usize;
        let mut valid_files_count = 0usize;

        let parse_started = Instant::now();
        let mut scan_ok = true;

        std::thread::scope(|scope| {
            let mut job_slices: Vec<MftReadJob<'_>> = Vec::with_capacity(specs.len());
            {
                let mut rem_slots = slots.as_mut_slice();
                let mut cursor_rec = 0usize;
                for spec in specs {
                    let s = spec.start_rec as usize;
                    let cnt = spec.valid_len / rec_size;
                    let skip = s.saturating_sub(cursor_rec);
                    if skip <= rem_slots.len() {
                        let (_, after_skip) = rem_slots.split_at_mut(skip);
                        let take = cnt.min(after_skip.len());
                        let (slice, rest) = after_skip.split_at_mut(take);
                        rem_slots = rest;
                        cursor_rec = s + take;
                        job_slices.push(MftReadJob {
                            spec,
                            slot_slice: slice,
                        });
                    }
                }
            }

            let (chunk_tx, chunk_rx) =
                mpsc::sync_channel::<(Vec<u8>, usize, u64, &mut [MftSlot])>(buf_count);
            let (recycle_tx, recycle_rx) = mpsc::sync_channel::<Vec<u8>>(buf_count);
            let chunk_rx_shared = std::sync::Arc::new(std::sync::Mutex::new(chunk_rx));

            let reader_handle = scope.spawn(move || -> bool {
                let mut free_bufs: Vec<Vec<u8>> = (0..buf_count)
                    .map(|_| vec![0u8; buf_alloc_size])
                    .collect();

                for job in job_slices {
                    if counters.is_cancelled() {
                        return false;
                    }
                    let mut buf = if let Some(b) = free_bufs.pop() {
                        b
                    } else if let Ok(b) = recycle_rx.recv() {
                        b
                    } else {
                        return false;
                    };
                    super::disk_limiter().throttle(job.spec.valid_len as u64);
                    if !read_exact_at(handle_raw, job.spec.disk_offset, &mut buf[..job.spec.to_read]) {
                        return false;
                    }
                    if chunk_tx
                        .send((buf, job.spec.valid_len, job.spec.start_rec, job.slot_slice))
                        .is_err()
                    {
                        return false;
                    }
                }
                true
            });

            let mut worker_handles = Vec::with_capacity(num_workers);
            for w_idx in 0..num_workers {
                let rx_shared = std::sync::Arc::clone(&chunk_rx_shared);
                let recycle_tx_w = recycle_tx.clone();
                let chunk_id = w_idx as u16;
                worker_handles.push(scope.spawn(move || {
                    let mut local_names = String::with_capacity(2 * 1024 * 1024);
                    let mut local_ext: Vec<(u64, u64)> = Vec::new();
                    let mut local_skipped = 0u64;
                    let mut local_nodes = 0usize;
                    let mut local_files = 0usize;

                    loop {
                        let item = {
                            let Ok(rx) = rx_shared.lock() else {
                                break;
                            };
                            rx.recv().ok()
                        };
                        let Some((mut buf, valid_len, start_rec, slot_slice)) = item else {
                            break;
                        };
                        if counters.is_cancelled() {
                            let _ = recycle_tx_w.send(buf);
                            continue;
                        }

                        let raw_slice = &mut buf[..valid_len];
                        let mut batch_files = 0u64;
                        let mut batch_dirs = 0u64;
                        let mut batch_bytes = 0u64;

                        for (i, (rec_raw, dst_slot)) in raw_slice
                            .chunks_exact_mut(rec_size)
                            .zip(slot_slice.iter_mut())
                            .enumerate()
                        {
                            let rec_num = start_rec + i as u64;
                            match parse_mft_record_into(
                                rec_raw,
                                rec_num,
                                sector_size,
                                chunk_id,
                                &mut local_names,
                            ) {
                                MftParseOutcome::Empty => {}
                                MftParseOutcome::SkippedReparse => {
                                    local_skipped += 1;
                                }
                                MftParseOutcome::ExtData(base_rec, data_sz) => {
                                    local_ext.push((base_rec, data_sz));
                                }
                                MftParseOutcome::Entry {
                                    slot,
                                    is_dir,
                                    data_size,
                                } => {
                                    *dst_slot = slot;
                                    local_nodes += 1;
                                    if is_dir {
                                        batch_dirs += 1;
                                    } else {
                                        batch_files += 1;
                                        batch_bytes += data_size;
                                        local_files += 1;
                                    }
                                }
                            }
                        }

                        counters.mft_records.fetch_add((valid_len / rec_size) as u64, Ordering::Relaxed);
                        let _ = recycle_tx_w.send(buf);

                        if batch_files > 0 {
                            counters.files.fetch_add(batch_files, Ordering::Relaxed);
                            counters.bytes.fetch_add(batch_bytes, Ordering::Relaxed);
                        }
                        if batch_dirs > 0 {
                            counters.dirs.fetch_add(batch_dirs, Ordering::Relaxed);
                        }
                    }

                    (local_names, local_ext, local_skipped, local_nodes, local_files)
                }));
            }
            drop(recycle_tx);

            if let Ok(reader_ok) = reader_handle.join() {
                if !reader_ok {
                    scan_ok = false;
                }
            } else {
                scan_ok = false;
            }

            for wh in worker_handles {
                match wh.join() {
                    Ok((w_names, w_ext, w_skip, w_nodes, w_files)) => {
                        name_chunks.push(w_names);
                        ext_records.extend(w_ext);
                        skipped += w_skip;
                        valid_nodes_count += w_nodes;
                        valid_files_count += w_files;
                    }
                    Err(_) => {
                        name_chunks.push(String::new());
                        scan_ok = false;
                    }
                }
            }
        });

        if counters.is_cancelled() || !scan_ok {
            return None;
        }

        counters
            .directory_walk_ms
            .store(parse_started.elapsed().as_millis() as u64, Ordering::Relaxed);

        counters.set_phase(super::ScanPhase::BuildingTree);
        for (base_rec, data_size) in ext_records {
            if let Some(slot) = slots.get_mut(base_rec as usize) {
                if (slot.flags & 1) != 0 && (slot.flags & 2) == 0 && data_size > slot.size {
                    slot.size = data_size;
                }
            }
        }

        let root_idx = 5usize;
        if slots.get(root_idx).is_none_or(|s| (s.flags & 1) == 0) {
            return None;
        }

        let n_slots = slots.len();
        for rec_id in 0..n_slots {
            if rec_id % 16384 == 0 && counters.is_cancelled() { return None; }
            if rec_id == root_idx {
                continue;
            }
            let s = slots[rec_id];
            if (s.flags & 1) == 0 || s.name_len == 0 {
                continue;
            }
            let parent = s.parent as usize;
            if parent < n_slots && (slots[parent].flags & 1) != 0 {
                let prev_head_p1 = slots[parent].first_child_p1;
                slots[parent].first_child_p1 = (rec_id + 1) as u32;
                slots[parent].child_count = slots[parent].child_count.saturating_add(1);
                slots[rec_id].next_sibling_p1 = prev_head_p1;
            }
        }

        let root_chunk = name_chunks.len().min(u16::MAX as usize) as u16;
        name_chunks.push(root_name.to_owned());
        let root_name_len = root_name.len().min(u16::MAX as usize) as u16;

        let mut nodes: Vec<FsNode> = Vec::with_capacity(valid_nodes_count + 1);
        let mut children_arena: Vec<u32> = Vec::with_capacity(valid_nodes_count + 1);
        let mut file_ids: Vec<u32> = Vec::with_capacity(valid_files_count + 1);

        fn build_node(
            rec_id: usize,
            parent_id: u32,
            override_name: Option<(u16, u16)>,
            depth: usize,
            slots: &[MftSlot],
            nodes: &mut Vec<FsNode>,
            children_arena: &mut Vec<u32>,
            file_ids: &mut Vec<u32>,
        ) -> Option<u32> {
            if depth > 256 || rec_id >= slots.len() {
                return None;
            }
            let s = slots[rec_id];
            if (s.flags & 1) == 0 {
                return None;
            }
            let is_dir = (s.flags & 2) != 0;
            let (name_chunk, name_off, name_len) = match override_name {
                Some((chunk, len)) => (chunk, 0, len),
                None => (s.name_chunk, s.name_off, s.name_len),
            };
            let id = nodes.len() as u32;
            nodes.push(FsNode {
                parent: parent_id,
                is_dir,
                size: s.size,
                file_count: if is_dir { 0 } else { 1 },
                dir_count: 0,
                name_chunk,
                name_len,
                name_off,
                children_start: 0,
                children_len: 0,
            });
            if !is_dir {
                file_ids.push(id);
                return Some(id);
            }

            let c_start = children_arena.len();
            let cap = s.child_count as usize;
            children_arena.resize(c_start + cap, 0);
            let mut written = 0usize;
            let mut total_size = 0u64;
            let mut total_files = 0u32;
            let mut total_dirs = 0u32;

            let mut cur_p1 = s.first_child_p1;
            while cur_p1 != 0 {
                let child_rec = (cur_p1 - 1) as usize;
                let next_p1 = slots[child_rec].next_sibling_p1;
                if let Some(cid) = build_node(
                    child_rec,
                    id,
                    None,
                    depth + 1,
                    slots,
                    nodes,
                    children_arena,
                    file_ids,
                ) {
                    let c = &nodes[cid as usize];
                    total_size += c.size;
                    total_files = total_files.saturating_add(c.file_count);
                    if c.is_dir {
                        total_dirs = total_dirs.saturating_add(1 + c.dir_count);
                    }
                    if written < cap {
                        children_arena[c_start + written] = cid;
                        written += 1;
                    } else {
                        children_arena.insert(c_start + written, cid);
                        written += 1;
                    }
                }
                cur_p1 = next_p1;
            }

            let nodes_ref = &nodes;
            let children = &mut children_arena[c_start..c_start + written];
            let compare = |&a: &u32, &b: &u32| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size);
            if written >= 8192 && super::cpu_limit_pct() >= 100 {
                children.par_sort_unstable_by(compare);
            } else {
                children.sort_unstable_by(compare);
            }

            let node = &mut nodes[id as usize];
            node.size = total_size;
            node.file_count = total_files;
            node.dir_count = total_dirs;
            node.children_start = c_start as u32;
            node.children_len = written as u32;
            Some(id)
        }

        build_node(
            root_idx,
            NO_PARENT,
            Some((root_chunk, root_name_len)),
            0,
            &slots,
            &mut nodes,
            &mut children_arena,
            &mut file_ids,
        )?;

        Some((nodes, name_chunks, children_arena, file_ids, skipped))
    }
}

#[cfg(not(windows))]
mod ntfs_mft {
    use super::{FsNode, ScanCounters};
    use std::path::Path;

    pub fn try_scan_ntfs(
        _root: &Path,
        _root_name: &str,
        _counters: &ScanCounters,
    ) -> Option<(Vec<FsNode>, Vec<String>, Vec<u32>, Vec<u32>, u64)> {
        None
    }
}

#[cfg(not(windows))]
mod win_fast {
    use super::{RawDirTree, RawFile, ScanCounters};
    use std::fs;
    use std::path::Path;
    use std::sync::atomic::Ordering;

    pub fn list_drives() -> Vec<super::DriveInfo> {
        vec![super::DriveInfo {
            root: "/".to_string(),
            total_bytes: 0,
            free_bytes: 0,
        }]
    }

    fn scan_dir_posix(path: &Path, name_off: u32, name_len: u16, counters: &ScanCounters) -> RawDirTree {
        if counters.is_cancelled() {
            return RawDirTree::empty(name_off, name_len, 0);
        }
        let Ok(rd) = fs::read_dir(path) else {
            return RawDirTree::empty(name_off, name_len, 1);
        };
        let mut dir_names = String::new();
        let mut files = Vec::new();
        let mut sub_entries = Vec::new();
        let mut skipped = 0u64;
        let mut bytes = 0u64;
        for item in rd {
            let Ok(entry) = item else {
                skipped += 1;
                continue;
            };
            let Ok(meta) = fs::symlink_metadata(entry.path()) else {
                skipped += 1;
                continue;
            };
            if meta.file_type().is_symlink() {
                skipped += 1;
                continue;
            }
            let n_str = entry.file_name().to_string_lossy().into_owned();
            let off = dir_names.len().min(u32::MAX as usize) as u32;
            dir_names.push_str(&n_str);
            let len = (dir_names.len().saturating_sub(off as usize)).min(u16::MAX as usize) as u16;
            if meta.is_dir() {
                sub_entries.push((entry.path(), off, len));
            } else {
                let sz = meta.len();
                bytes += sz;
                files.push(RawFile {
                    name_off: off,
                    name_len: len,
                    size: sz,
                });
            }
        }
        counters.dirs.fetch_add(1, Ordering::Relaxed);
        if !files.is_empty() {
            counters.files.fetch_add(files.len() as u64, Ordering::Relaxed);
            counters.bytes.fetch_add(bytes, Ordering::Relaxed);
        }
        let subdirs: Vec<RawDirTree> = sub_entries
            .into_iter()
            .map(|(p, o, l)| scan_dir_posix(&p, o, l, counters))
            .collect();
        let size = bytes + subdirs.iter().map(|d| d.size).sum::<u64>();
        RawDirTree {
            name_off,
            name_len,
            dir_names,
            files,
            subdirs,
            skipped,
            size,
            sorted_children: Vec::new(),
        }
    }

    pub fn scan_tree(root: &Path, counters: &ScanCounters) -> RawDirTree {
        scan_dir_posix(root, 0, 0, counters)
    }
}

pub fn list_drives() -> Vec<DriveInfo> {
    win_fast::list_drives()
}

struct SubtreeArena {
    nodes: Vec<FsNode>,
    names: String,
    children: Vec<u32>,
    file_ids: Vec<u32>,
    skipped: u64,
}

fn flatten_subtree_into(
    raw: RawDirTree,
    parent: u32,
    name_off: u32,
    name_len: u16,
    name_chunk: u16,
    out: &mut SubtreeArena,
) -> u32 {
    out.skipped += raw.skipped;
    let id = out.nodes.len() as u32;
    out.nodes.push(FsNode {
        parent,
        is_dir: true,
        size: raw.size,
        file_count: 0,
        dir_count: 0,
        name_chunk,
        name_len,
        name_off,
        children_start: 0,
        children_len: 0,
    });

    let base_name_off = out.names.len() as u32;
    out.names.push_str(&raw.dir_names);

    let count = raw.subdirs.len() + raw.files.len();
    let c_start = out.children.len();
    out.children.resize(c_start + count, 0);

    let mut total_files = 0u32;
    let mut total_dirs = 0u32;
    let mut child_idx = 0usize;

    for sub in raw.subdirs {
        let s_off = base_name_off.saturating_add(sub.name_off);
        let s_len = sub.name_len;
        let child_id = flatten_subtree_into(sub, id, s_off, s_len, name_chunk, out);
        let child = &out.nodes[child_id as usize];
        total_files = total_files.saturating_add(child.file_count);
        total_dirs = total_dirs.saturating_add(1 + child.dir_count);
        out.children[c_start + child_idx] = child_id;
        child_idx += 1;
    }

    for f in raw.files {
        let fid = out.nodes.len() as u32;
        total_files = total_files.saturating_add(1);
        out.nodes.push(FsNode {
            parent: id,
            is_dir: false,
            size: f.size,
            file_count: 1,
            dir_count: 0,
            name_chunk,
            name_len: f.name_len,
            name_off: base_name_off.saturating_add(f.name_off),
            children_start: 0,
            children_len: 0,
        });
        out.file_ids.push(fid);
        out.children[c_start + child_idx] = fid;
        child_idx += 1;
    }

    if raw.sorted_children.is_empty() {
        let nodes_ref = &out.nodes;
        out.children[c_start..c_start + count]
            .sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
    } else {
        let mut perm = raw.sorted_children;
        for slot in &mut perm {
            *slot = out.children[c_start + *slot as usize];
        }
        out.children[c_start..c_start + count].copy_from_slice(&perm);
    }

    let node = &mut out.nodes[id as usize];
    node.file_count = total_files;
    node.dir_count = total_dirs;
    node.children_start = c_start as u32;
    node.children_len = count as u32;
    id
}

fn flatten_raw_parallel(
    mut raw: RawDirTree,
    root_name: &str,
) -> (Vec<FsNode>, Vec<String>, Vec<u32>, Vec<u32>, u64) {
    let mut skipped_total = raw.skipped;
    let root_subdirs = std::mem::take(&mut raw.subdirs);
    let root_files = std::mem::take(&mut raw.files);
    let mut root_names = std::mem::take(&mut raw.dir_names);
    root_names.reserve(root_name.len());
    let root_n_off = root_names.len() as u32;
    root_names.push_str(root_name);
    let root_n_len = root_name.len().min(u16::MAX as usize) as u16;

    if root_subdirs.len() <= 1 {
        let mut out = SubtreeArena {
            nodes: Vec::with_capacity(1024),
            names: String::with_capacity(root_names.len() + 4096),
            children: Vec::with_capacity(1024),
            file_ids: Vec::with_capacity(512),
            skipped: 0,
        };
        raw.subdirs = root_subdirs;
        raw.files = root_files;
        raw.dir_names = root_names;
        flatten_subtree_into(raw, NO_PARENT, root_n_off, root_n_len, 0, &mut out);
        return (
            out.nodes,
            vec![out.names],
            out.children,
            out.file_ids,
            out.skipped,
        );
    }

    let sub_arenas: Vec<(u32, u16, SubtreeArena)> = root_subdirs
        .into_par_iter()
        .map(|sub| {
            let mut out = SubtreeArena {
                nodes: Vec::with_capacity(256),
                names: String::with_capacity(4096),
                children: Vec::with_capacity(256),
                file_ids: Vec::with_capacity(128),
                skipped: 0,
            };
            let s_off = sub.name_off;
            let s_len = sub.name_len;
            flatten_subtree_into(sub, NO_PARENT, s_off, s_len, 0, &mut out);
            (s_off, s_len, out)
        })
        .collect();

    let top_count = sub_arenas.len() + root_files.len();
    let total_nodes = 1
        + root_files.len()
        + sub_arenas
            .iter()
            .map(|(_, _, a)| a.nodes.len())
            .sum::<usize>();
    let total_children = top_count
        + sub_arenas
            .iter()
            .map(|(_, _, a)| a.children.len())
            .sum::<usize>();
    let total_files_est = root_files.len()
        + sub_arenas
            .iter()
            .map(|(_, _, a)| a.file_ids.len())
            .sum::<usize>();

    let mut nodes = Vec::with_capacity(total_nodes);
    let mut name_chunks = Vec::with_capacity(1 + sub_arenas.len());
    name_chunks.push(root_names);
    let mut children_arena = Vec::with_capacity(total_children);
    let mut file_ids = Vec::with_capacity(total_files_est);

    nodes.push(FsNode {
        parent: NO_PARENT,
        is_dir: true,
        size: raw.size,
        file_count: 0,
        dir_count: 0,
        name_chunk: 0,
        name_len: root_n_len,
        name_off: root_n_off,
        children_start: 0,
        children_len: top_count as u32,
    });
    children_arena.resize(top_count, 0);

    let mut total_files = 0u32;
    let mut total_dirs = 0u32;
    let mut top_idx = 0usize;

    for (orig_off, orig_len, sub) in sub_arenas {
        skipped_total += sub.skipped;
        let chunk_idx = name_chunks.len() as u16;
        let mut sub_names = sub.names;
        let root_slice_in_0 = name_chunks[0]
            .get(orig_off as usize..orig_off as usize + orig_len as usize)
            .unwrap_or("")
            .to_owned();
        let sub_root_name_off = sub_names.len() as u32;
        sub_names.push_str(&root_slice_in_0);
        name_chunks.push(sub_names);

        let node_base = nodes.len() as u32;
        let child_base = children_arena.len() as u32;
        children_arena[top_idx] = node_base;
        top_idx += 1;

        if let Some(sub_root) = sub.nodes.first() {
            total_files = total_files.saturating_add(sub_root.file_count);
            total_dirs = total_dirs.saturating_add(1 + sub_root.dir_count);
        }

        for (i, mut n) in sub.nodes.into_iter().enumerate() {
            if i == 0 {
                n.parent = 0;
                n.name_chunk = chunk_idx;
                n.name_off = sub_root_name_off;
                n.name_len = orig_len;
            } else {
                n.parent += node_base;
                n.name_chunk = chunk_idx;
            }
            if n.children_len > 0 {
                n.children_start += child_base;
            }
            nodes.push(n);
        }
        for cid in sub.children {
            children_arena.push(cid + node_base);
        }
        for fid in sub.file_ids {
            file_ids.push(fid + node_base);
        }
    }

    for f in root_files {
        let fid = nodes.len() as u32;
        total_files = total_files.saturating_add(1);
        nodes.push(FsNode {
            parent: 0,
            is_dir: false,
            size: f.size,
            file_count: 1,
            dir_count: 0,
            name_chunk: 0,
            name_len: f.name_len,
            name_off: f.name_off,
            children_start: 0,
            children_len: 0,
        });
        file_ids.push(fid);
        children_arena[top_idx] = fid;
        top_idx += 1;
    }

    if raw.sorted_children.len() == top_count {
        let mut permutation = raw.sorted_children;
        for slot in &mut permutation {
            *slot = children_arena[*slot as usize];
        }
        children_arena[..top_count].copy_from_slice(&permutation);
    } else {
        let nodes_ref = &nodes;
        children_arena[..top_count]
            .sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
    }
    nodes[0].file_count = total_files;
    nodes[0].dir_count = total_dirs;

    (nodes, name_chunks, children_arena, file_ids, skipped_total)
}

#[inline]
fn pack_ext_key(ext: &str) -> Option<u64> {
    let bytes = ext.as_bytes();
    if bytes.len() > 7 {
        return None;
    }
    let mut k = (bytes.len() as u64) << 56;
    for (i, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            return None;
        }
        k |= (b.to_ascii_lowercase() as u64) << (i * 8);
    }
    Some(k)
}

#[inline]
fn unpack_ext_key(k: u64) -> String {
    let len = ((k >> 56) & 0x0F) as usize;
    let mut buf = [0u8; 7];
    for (i, b) in buf.iter_mut().take(len).enumerate() {
        *b = ((k >> (i * 8)) & 0xFF) as u8;
    }
    String::from_utf8_lossy(&buf[..len]).into_owned()
}

struct ExtBucket {
    fast: HashMap<u64, (u32, u64)>,
    slow: HashMap<String, (u32, u64)>,
}

impl ExtBucket {
    fn with_capacity(cap: usize) -> Self {
        Self {
            fast: HashMap::with_capacity(cap),
            slow: HashMap::new(),
        }
    }

    #[inline]
    fn add(&mut self, ext: &str, size: u64) {
        if let Some(k) = pack_ext_key(ext) {
            let e = self.fast.entry(k).or_insert((0, 0));
            e.0 = e.0.saturating_add(1);
            e.1 += size;
        } else {
            let key = ext.to_ascii_lowercase();
            let e = self.slow.entry(key).or_insert((0, 0));
            e.0 = e.0.saturating_add(1);
            e.1 += size;
        }
    }

    fn merge(&mut self, mut other: Self) {
        if self.fast.len() < other.fast.len() {
            std::mem::swap(&mut self.fast, &mut other.fast);
        }
        if self.slow.len() < other.slow.len() {
            std::mem::swap(&mut self.slow, &mut other.slow);
        }
        for (k, (c, s)) in other.fast {
            let e = self.fast.entry(k).or_insert((0, 0));
            e.0 = e.0.saturating_add(c);
            e.1 += s;
        }
        for (k, (c, s)) in other.slow {
            let e = self.slow.entry(k).or_insert((0, 0));
            e.0 = e.0.saturating_add(c);
            e.1 += s;
        }
    }
}

pub(crate) fn compute_extension_stats(
    nodes: &[FsNode],
    name_chunks: &[String],
    file_ids: &[u32],
) -> Vec<ExtensionStat> {
    let acc_chunk = |chunk: &[u32]| {
        let mut local = ExtBucket::with_capacity(128);
        for &fid in chunk {
            let Some(node) = nodes.get(fid as usize) else {
                continue;
            };
            if node.parent == NO_PARENT {
                continue;
            }
            let name = name_chunks
                .get(node.name_chunk as usize)
                .and_then(|c| {
                    let s = node.name_off as usize;
                    c.get(s..s + node.name_len as usize)
                })
                .unwrap_or("");
            local.add(ext_from_name(name), node.size);
        }
        local
    };

    let merged = if file_ids.len() >= 8192 {
        let chunk_size = (file_ids.len() / (rayon::current_num_threads() * 4).max(1)).max(16_384);
        file_ids
            .par_chunks(chunk_size)
            .map(acc_chunk)
            .reduce(
                || ExtBucket::with_capacity(128),
                |mut a, b| {
                    a.merge(b);
                    a
                },
            )
    } else {
        acc_chunk(file_ids)
    };

    let mut stats: Vec<ExtensionStat> =
        Vec::with_capacity(merged.fast.len() + merged.slow.len());
    for (k, (file_count, total_bytes)) in merged.fast {
        let ext = unpack_ext_key(k);
        let category = category_name(&ext);
        stats.push(ExtensionStat {
            ext: ext.into_boxed_str(),
            category,
            file_count,
            total_bytes,
        });
    }
    for (ext, (file_count, total_bytes)) in merged.slow {
        let category = category_name(&ext);
        stats.push(ExtensionStat {
            ext: ext.into_boxed_str(),
            category,
            file_count,
            total_bytes,
        });
    }
    stats.sort_unstable_by(|a, b| b.total_bytes.cmp(&a.total_bytes));
    stats
}

pub fn scan_path(root: &Path, counters: &ScanCounters) -> ScanReport {
    let started = Instant::now();
    let root_name: Box<str> = root
        .file_name()
        .and_then(|n| n.to_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_owned().into_boxed_str())
        .unwrap_or_else(|| root.display().to_string().into_boxed_str());

    let mut scan_engine = "NtQueryDirectoryFile";
    let (mut nodes, name_chunks, children_arena, mut file_ids, skipped_entries) =
        if let Some(mft_res) = ntfs_mft::try_scan_ntfs(root, &root_name, counters) {
            scan_engine = "NTFS $MFT";
            mft_res
        } else if !counters.is_cancelled() {
            counters.set_phase(ScanPhase::Enumerating);
            counters.files.store(0, Ordering::Relaxed);
            counters.dirs.store(0, Ordering::Relaxed);
            counters.bytes.store(0, Ordering::Relaxed);

            let threads = effective_worker_threads(true);
            let walk_started = Instant::now();
            let raw = match rayon::ThreadPoolBuilder::new().num_threads(threads).build() {
                Ok(pool) => pool.install(|| win_fast::scan_tree(root, counters)),
                Err(_) => win_fast::scan_tree(root, counters),
            };
            counters
                .directory_walk_ms
                .store(walk_started.elapsed().as_millis() as u64, Ordering::Relaxed);
            counters.set_phase(ScanPhase::BuildingTree);
            if counters.is_cancelled() {
                (Vec::new(), Vec::new(), Vec::new(), Vec::new(), 0)
            } else {
                run_in_cpu_pool(false, || flatten_raw_parallel(raw, &root_name))
            }
        } else {
            (Vec::new(), Vec::new(), Vec::new(), Vec::new(), 0)
        };

    let cancelled = counters.is_cancelled();
    if cancelled {
        return ScanReport {
            root: root.to_path_buf(),
            nodes: Vec::new(),
            name_chunks: Vec::new(),
            children_arena: Vec::new(),
            largest_files: Vec::new(),
            extensions: Vec::new(),
            total_bytes: 0,
            total_files: 0,
            total_dirs: 0,
            skipped_entries: 0,
            duration_ms: started.elapsed().as_millis() as u64,
            scan_engine,
            cancelled: true,
        };
    }

    counters
        .tree_ready_ms
        .store(started.elapsed().as_millis() as u64, Ordering::Relaxed);
    counters.set_phase(ScanPhase::Indexing);
    let (extensions, pairs) = run_in_cpu_pool(false, || {
        let extensions = || compute_extension_stats(&nodes, &name_chunks, &file_ids);
        let sorted_pairs = || {
            let mut pairs: Vec<(u64, u32)> = file_ids
                .par_iter()
                .map(|&id| (nodes[id as usize].size, id))
                .collect();
            pairs.par_sort_unstable_by(|a, b| b.0.cmp(&a.0));
            pairs
        };
        if file_ids.len() >= 250_000 {
            rayon::join(extensions, sorted_pairs)
        } else {
            (extensions(), sorted_pairs())
        }
    });
    for (id, (_, sorted_id)) in file_ids.iter_mut().zip(pairs) {
        *id = sorted_id;
    }
    if ram_limit_mb() < 2048 {
        nodes.shrink_to_fit();
        file_ids.shrink_to_fit();
    }

    let total_bytes = nodes.first().map(|n| n.size).unwrap_or(0);
    let total_files = nodes.first().map(|n| n.file_count as u64).unwrap_or(0);
    let total_dirs = nodes.first().map(|n| n.dir_count as u64).unwrap_or(0);

    ScanReport {
        root: root.to_path_buf(),
        nodes,
        name_chunks,
        children_arena,
        largest_files: file_ids,
        extensions,
        total_bytes,
        total_files,
        total_dirs,
        skipped_entries,
        duration_ms: started.elapsed().as_millis() as u64,
        scan_engine,
        cancelled: counters.is_cancelled(),
    }
}

fn rel_components_from_root(root: &Path, full: &Path) -> Option<Vec<String>> {
    if let Ok(rel) = full.strip_prefix(root) {
        let comps: Vec<String> = rel
            .components()
            .filter_map(|c| match c {
                std::path::Component::Normal(s) => Some(s.to_string_lossy().into_owned()),
                _ => None,
            })
            .collect();
        return Some(comps);
    }
    let root_s = root
        .to_string_lossy()
        .replace('/', "\\")
        .trim_end_matches('\\')
        .to_string();
    let full_s = full.to_string_lossy().replace('/', "\\");
    let full_s = full_s.trim_end_matches('\\');
    if full_s.eq_ignore_ascii_case(&root_s) {
        return Some(Vec::new());
    }
    let (prefix, rest) = (full_s.get(..root_s.len())?, full_s.get(root_s.len()..)?);
    if !prefix.eq_ignore_ascii_case(&root_s) || !rest.starts_with('\\') {
        return None;
    }
    let comps: Vec<String> = rest[1..]
        .split('\\')
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .collect();
    Some(comps)
}

impl ScanReport {
    pub(crate) fn excluded_folder_id(&self, path: &Path) -> Option<u32> {
        if rel_components_from_root(path, &self.root).is_some() {
            return self.nodes.first().map(|_| 0);
        }
        let mut id = 0;
        for component in rel_components_from_root(&self.root, path)? {
            id = self.find_child(id, &component)?;
        }
        self.nodes
            .get(id as usize)
            .filter(|node| node.is_dir)
            .map(|_| id)
    }

    fn push_name(&mut self, s: &str) -> (u16, u32, u16) {
        let need_new = self
            .name_chunks
            .last()
            .is_none_or(|c| c.len().saturating_add(s.len()) > 128 * 1024 * 1024);
        if need_new {
            self.name_chunks.push(String::with_capacity(s.len().max(4096)));
        }
        let chunk_idx = (self.name_chunks.len() - 1) as u16;
        let chunk = &mut self.name_chunks[chunk_idx as usize];
        let off = chunk.len() as u32;
        chunk.push_str(s);
        let len = s.len().min(u16::MAX as usize) as u16;
        (chunk_idx, off, len)
    }

    fn set_node_children(&mut self, id: u32, kids: &[u32]) {
        let old_start = self.nodes[id as usize].children_start as usize;
        let old_len = self.nodes[id as usize].children_len as usize;
        if kids.len() <= old_len {
            self.children_arena[old_start..old_start + kids.len()].copy_from_slice(kids);
            self.nodes[id as usize].children_len = kids.len() as u32;
        } else {
            let new_start = self.children_arena.len() as u32;
            self.children_arena.extend_from_slice(kids);
            self.nodes[id as usize].children_start = new_start;
            self.nodes[id as usize].children_len = kids.len() as u32;
        }
    }

    fn find_child(&self, dir_id: u32, name: &str) -> Option<u32> {
        for &cid in self.node_children(dir_id) {
            if self.nodes.get(cid as usize).is_some()
                && self.node_name(cid).eq_ignore_ascii_case(name)
            {
                return Some(cid);
            }
        }
        None
    }

    fn sort_dir_children(&mut self, dir_id: u32) {
        let start = self.nodes[dir_id as usize].children_start as usize;
        let len = self.nodes[dir_id as usize].children_len as usize;
        let nodes_ref = &self.nodes;
        if let Some(slice) = self.children_arena.get_mut(start..start + len) {
            slice.sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
        }
    }

    fn propagate_delta_up(&mut self, start_dir: u32, size_delta: i64, file_delta: i64, dir_delta: i64) {
        let mut cur = start_dir;
        loop {
            let Some(node) = self.nodes.get_mut(cur as usize) else {
                break;
            };
            if size_delta >= 0 {
                node.size = node.size.saturating_add(size_delta as u64);
            } else {
                node.size = node.size.saturating_sub(size_delta.unsigned_abs());
            }
            if file_delta >= 0 {
                node.file_count = node.file_count.saturating_add(file_delta as u32);
            } else {
                node.file_count = node.file_count.saturating_sub(file_delta.unsigned_abs() as u32);
            }
            if dir_delta >= 0 {
                node.dir_count = node.dir_count.saturating_add(dir_delta as u32);
            } else {
                node.dir_count = node.dir_count.saturating_sub(dir_delta.unsigned_abs() as u32);
            }
            let parent = node.parent;
            self.sort_dir_children(cur);
            if parent == NO_PARENT {
                break;
            }
            cur = parent;
        }
        if let Some(root_node) = self.nodes.first() {
            self.total_bytes = root_node.size;
            self.total_files = root_node.file_count as u64;
            self.total_dirs = root_node.dir_count as u64;
        }
    }

    fn tombstone_subtree(&mut self, root_id: u32) {
        let mut stack = vec![root_id];
        while let Some(id) = stack.pop() {
            if let Some(node) = self.nodes.get_mut(id as usize) {
                let s = node.children_start as usize;
                let e = s + node.children_len as usize;
                if let Some(kids) = self.children_arena.get(s..e) {
                    stack.extend_from_slice(kids);
                }
                node.parent = NO_PARENT;
                node.size = 0;
                node.file_count = 0;
                node.dir_count = 0;
                node.children_len = 0;
            }
        }
    }

    fn remove_node_id(&mut self, target_id: u32) -> bool {
        let Some(node) = self.nodes.get(target_id as usize) else {
            return false;
        };
        let parent = node.parent;
        if parent == NO_PARENT {
            return false;
        }
        let rm_size = node.size as i64;
        let rm_files = node.file_count as i64;
        let rm_dirs = node.dir_count as i64 + if node.is_dir { 1 } else { 0 };

        let mut kids = self.node_children(parent).to_vec();
        let before = kids.len();
        kids.retain(|&c| c != target_id);
        if before == kids.len() {
            return false;
        }
        self.set_node_children(parent, &kids);

        self.tombstone_subtree(target_id);
        self.propagate_delta_up(parent, -rm_size, -rm_files, -rm_dirs);
        true
    }

    pub fn remove_paths(&mut self, paths: &[PathBuf]) -> bool {
        if self.nodes.is_empty() || paths.is_empty() {
            return false;
        }
        let mut changed = false;
        for full in paths {
            let Some(comps) = rel_components_from_root(&self.root, full) else {
                continue;
            };
            if comps.is_empty() {
                continue;
            }
            let mut cur = 0u32;
            let mut found = true;
            for name in comps {
                if let Some(next) = self.find_child(cur, &name) {
                    cur = next;
                } else {
                    found = false;
                    break;
                }
            }
            if found && self.remove_node_id(cur) {
                changed = true;
            }
        }
        if changed {
            let nodes_ref = &self.nodes;
            self.largest_files
                .retain(|&fid| nodes_ref.get(fid as usize).is_some_and(|n| n.parent != NO_PARENT));
            self.extensions =
                compute_extension_stats(&self.nodes, &self.name_chunks, &self.largest_files);
        }
        changed
    }

    pub fn apply_fs_changes(&mut self, paths: &[PathBuf]) -> bool {
        if self.nodes.is_empty() || paths.is_empty() {
            return false;
        }
        let mut changed = false;
        let mut top_dirty = false;

        for full in paths {
            let Some(comps) = rel_components_from_root(&self.root, full) else {
                continue;
            };
            if comps.is_empty() {
                continue;
            }
            let meta_res = std::fs::symlink_metadata(full);

            let mut cur = 0u32;
            let mut missing_parent = false;
            for dir_name in &comps[..comps.len() - 1] {
                if let Some(next) = self.find_child(cur, dir_name) {
                    cur = next;
                } else if meta_res.is_ok() {
                    let (name_chunk, name_off, name_len) = self.push_name(dir_name);
                    let new_dir_id = self.nodes.len() as u32;
                    self.nodes.push(FsNode {
                        parent: cur,
                        is_dir: true,
                        size: 0,
                        file_count: 0,
                        dir_count: 0,
                        name_chunk,
                        name_len,
                        name_off,
                        children_start: 0,
                        children_len: 0,
                    });
                    let mut kids = self.node_children(cur).to_vec();
                    kids.push(new_dir_id);
                    self.set_node_children(cur, &kids);
                    self.propagate_delta_up(cur, 0, 0, 1);
                    cur = new_dir_id;
                    changed = true;
                } else {
                    missing_parent = true;
                    break;
                }
            }
            if missing_parent {
                continue;
            }

            let leaf_name = &comps[comps.len() - 1];
            let existing = self.find_child(cur, leaf_name);

            match meta_res {
                Err(_) => {
                    if let Some(nid) = existing {
                        if self.remove_node_id(nid) {
                            changed = true;
                            top_dirty = true;
                        }
                    }
                }
                Ok(meta) if !meta.file_type().is_symlink() => {
                    if meta.is_dir() {
                        if existing.is_none() {
                            let (name_chunk, name_off, name_len) = self.push_name(leaf_name);
                            let new_dir_id = self.nodes.len() as u32;
                            self.nodes.push(FsNode {
                                parent: cur,
                                is_dir: true,
                                size: 0,
                                file_count: 0,
                                dir_count: 0,
                                name_chunk,
                                name_len,
                                name_off,
                                children_start: 0,
                                children_len: 0,
                            });
                            let mut kids = self.node_children(cur).to_vec();
                            kids.push(new_dir_id);
                            self.set_node_children(cur, &kids);
                            self.propagate_delta_up(cur, 0, 0, 1);
                            changed = true;
                        }
                    } else {
                        let new_size = meta.len();
                        if let Some(fid) = existing {
                            if !self.nodes[fid as usize].is_dir {
                                let old_size = self.nodes[fid as usize].size;
                                if new_size != old_size {
                                    self.nodes[fid as usize].size = new_size;
                                    let delta = new_size as i64 - old_size as i64;
                                    self.propagate_delta_up(cur, delta, 0, 0);
                                    changed = true;
                                    if new_size >= 262_144 || old_size >= 262_144 {
                                        top_dirty = true;
                                    }
                                }
                            }
                        } else {
                            let (name_chunk, name_off, name_len) = self.push_name(leaf_name);
                            let new_id = self.nodes.len() as u32;
                            self.nodes.push(FsNode {
                                parent: cur,
                                is_dir: false,
                                size: new_size,
                                file_count: 1,
                                dir_count: 0,
                                name_chunk,
                                name_len,
                                name_off,
                                children_start: 0,
                                children_len: 0,
                            });
                            let mut kids = self.node_children(cur).to_vec();
                            kids.push(new_id);
                            self.set_node_children(cur, &kids);
                            self.largest_files.push(new_id);
                            self.propagate_delta_up(cur, new_size as i64, 1, 0);
                            changed = true;
                            if new_size >= 262_144 || self.largest_files.len() < 1000 {
                                top_dirty = true;
                            }
                        }
                    }
                }
                Ok(_) => {}
            }
        }

        if top_dirty {
            let nodes_ref = &self.nodes;
            self.largest_files
                .retain(|&fid| nodes_ref.get(fid as usize).is_some_and(|n| n.parent != NO_PARENT));
            self.largest_files
                .sort_unstable_by(|&a, &b| nodes_ref[b as usize].size.cmp(&nodes_ref[a as usize].size));
            self.extensions =
                compute_extension_stats(&self.nodes, &self.name_chunks, &self.largest_files);
        }
        changed
    }
}

#[cfg(windows)]
pub mod fs_watcher {
    use super::win_fast::to_wide;
    use eframe::egui;
    use std::collections::HashSet;
    use std::path::{Path, PathBuf};
    use std::sync::mpsc::{self, Receiver};
    use std::thread::{self, JoinHandle};

    const FILE_LIST_DIRECTORY: u32 = 0x0001;
    const FILE_SHARE_ALL: u32 = 0x1 | 0x2 | 0x4;
    const OPEN_EXISTING: u32 = 3;
    const FILE_FLAG_BACKUP_SEMANTICS: u32 = 0x0200_0000;
    const FILE_FLAG_OVERLAPPED: u32 = 0x4000_0000;
    const FILE_NOTIFY_CHANGE_FILE_NAME: u32 = 0x0001;
    const FILE_NOTIFY_CHANGE_DIR_NAME: u32 = 0x0002;
    const FILE_NOTIFY_CHANGE_SIZE: u32 = 0x0008;
    const WAIT_OBJECT_0: u32 = 0;
    const ERROR_IO_PENDING: u32 = 997;

    #[repr(C)]
    struct Overlapped {
        internal: usize,
        internal_high: usize,
        offset: u32,
        offset_high: u32,
        h_event: isize,
    }

    extern "system" {
        fn CreateFileW(
            lp_file_name: *const u16,
            dw_desired_access: u32,
            dw_share_mode: u32,
            lp_security_attributes: *const std::ffi::c_void,
            dw_creation_disposition: u32,
            dw_flags_and_attributes: u32,
            h_template_file: isize,
        ) -> isize;
        fn CreateEventW(
            lp_event_attributes: *const std::ffi::c_void,
            b_manual_reset: i32,
            b_initial_state: i32,
            lp_name: *const u16,
        ) -> isize;
        fn SetEvent(h_event: isize) -> i32;
        fn ResetEvent(h_event: isize) -> i32;
        fn WaitForSingleObject(h_handle: isize, dw_milliseconds: u32) -> u32;
        fn WaitForMultipleObjects(
            n_count: u32,
            lp_handles: *const isize,
            b_wait_all: i32,
            dw_milliseconds: u32,
        ) -> u32;
        fn ReadDirectoryChangesW(
            h_directory: isize,
            lp_buffer: *mut u8,
            n_buffer_length: u32,
            b_watch_subtree: i32,
            dw_notify_filter: u32,
            lp_bytes_returned: *mut u32,
            lp_overlapped: *mut Overlapped,
            lp_completion_routine: *const std::ffi::c_void,
        ) -> i32;
        fn GetOverlappedResult(
            h_file: isize,
            lp_overlapped: *const std::ffi::c_void,
            lp_number_of_bytes_transferred: *mut u32,
            b_wait: i32,
        ) -> i32;
        fn CancelIo(h_file: isize) -> i32;
        fn GetLastError() -> u32;
        fn CloseHandle(h_object: isize) -> i32;
    }

    pub struct FsWatcher {
        stop_event: isize,
        handle: Option<JoinHandle<()>>,
        pub rx: Receiver<Vec<PathBuf>>,
    }

    impl FsWatcher {
        pub fn start(root: PathBuf, ctx: egui::Context) -> Option<Self> {
            let wide = to_wide(&root.to_string_lossy());
            let dir_handle = unsafe {
                CreateFileW(
                    wide.as_ptr(),
                    FILE_LIST_DIRECTORY,
                    FILE_SHARE_ALL,
                    std::ptr::null(),
                    OPEN_EXISTING,
                    FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OVERLAPPED,
                    0,
                )
            };
            if dir_handle == -1 || dir_handle == 0 {
                return None;
            }
            let stop_event = unsafe { CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()) };
            if stop_event == 0 {
                unsafe { CloseHandle(dir_handle) };
                return None;
            }
            let io_event = unsafe { CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()) };
            if io_event == 0 {
                unsafe {
                    CloseHandle(stop_event);
                    CloseHandle(dir_handle);
                }
                return None;
            }

            let (tx, rx) = mpsc::channel();
            let handle = thread::spawn(move || {
                let mut buf = vec![0u8; 64 * 1024];
                let mask = FILE_NOTIFY_CHANGE_FILE_NAME
                    | FILE_NOTIFY_CHANGE_DIR_NAME
                    | FILE_NOTIFY_CHANGE_SIZE;

                loop {
                    unsafe { ResetEvent(io_event) };
                    let mut ov = Overlapped {
                        internal: 0,
                        internal_high: 0,
                        offset: 0,
                        offset_high: 0,
                        h_event: io_event,
                    };
                    let mut dummy = 0u32;
                    let ok = unsafe {
                        ReadDirectoryChangesW(
                            dir_handle,
                            buf.as_mut_ptr(),
                            buf.len() as u32,
                            1,
                            mask,
                            &mut dummy,
                            &mut ov,
                            std::ptr::null(),
                        )
                    };
                    if ok == 0 && unsafe { GetLastError() } != ERROR_IO_PENDING {
                        break;
                    }

                    let handles = [stop_event, io_event];
                    let wait = unsafe { WaitForMultipleObjects(2, handles.as_ptr(), 0, u32::MAX) };
                    if wait != WAIT_OBJECT_0 + 1 {
                        // Keep the overlapped state and buffer alive until cancellation completes.
                        let mut transferred = 0u32;
                        unsafe {
                            CancelIo(dir_handle);
                            GetOverlappedResult(
                                dir_handle,
                                &mut ov as *mut Overlapped as *const std::ffi::c_void,
                                &mut transferred,
                                1,
                            );
                        }
                        break;
                    }

                    let mut transferred = 0u32;
                    if unsafe {
                        GetOverlappedResult(
                            dir_handle,
                            &mut ov as *mut Overlapped as *const std::ffi::c_void,
                            &mut transferred,
                            0,
                        )
                    } == 0
                    {
                        break;
                    }
                    if transferred == 0 {
                        continue;
                    }

                    let mut batch: HashSet<PathBuf> = HashSet::new();
                    Self::parse_notify_buf(&root, &buf[..transferred as usize], &mut batch);

                    // Coalesce rapid bursts over 200ms without spinning CPU
                    if unsafe { WaitForSingleObject(stop_event, 200) } == WAIT_OBJECT_0 {
                        break;
                    }

                    if !batch.is_empty() {
                        let list: Vec<PathBuf> = batch.into_iter().take(512).collect();
                        if tx.send(list).is_err() {
                            break;
                        }
                        ctx.request_repaint();
                    }
                }

                unsafe {
                    CloseHandle(io_event);
                    CloseHandle(dir_handle);
                }
            });

            Some(Self {
                stop_event,
                handle: Some(handle),
                rx,
            })
        }

        fn parse_notify_buf(root: &Path, buf: &[u8], out: &mut HashSet<PathBuf>) {
            let mut off = 0usize;
            while off + 12 <= buf.len() {
                let next_off = u32::from_le_bytes([buf[off], buf[off + 1], buf[off + 2], buf[off + 3]]) as usize;
                let name_bytes = u32::from_le_bytes([buf[off + 8], buf[off + 9], buf[off + 10], buf[off + 11]]) as usize;
                let name_start = off + 12;
                let name_end = (name_start + name_bytes).min(buf.len());
                if name_end > name_start {
                    let utf16: Vec<u16> = buf[name_start..name_end]
                        .chunks_exact(2)
                        .map(|c| u16::from_le_bytes([c[0], c[1]]))
                        .collect();
                    let rel = String::from_utf16_lossy(&utf16);
                    out.insert(root.join(rel));
                }
                if next_off == 0 || off + next_off > buf.len() {
                    break;
                }
                off += next_off;
            }
        }
    }

    impl Drop for FsWatcher {
        fn drop(&mut self) {
            unsafe {
                SetEvent(self.stop_event);
            }
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
            unsafe {
                CloseHandle(self.stop_event);
            }
        }
    }
}

#[cfg(not(windows))]
pub mod fs_watcher {
    use eframe::egui;
    use std::path::PathBuf;
    use std::sync::mpsc::{self, Receiver};

    pub struct FsWatcher {
        pub rx: Receiver<Vec<PathBuf>>,
    }

    impl FsWatcher {
        pub fn start(_root: PathBuf, _ctx: egui::Context) -> Option<Self> {
            let (_tx, rx) = mpsc::channel();
            Some(Self { rx })
        }
    }
}

pub struct DeleteResult {
    pub deleted_count: usize,
    pub freed_bytes: u64,
    pub deleted_paths: Vec<PathBuf>,
    pub errors: Vec<String>,
}

pub fn delete_targets(items: &[(PathBuf, u64, bool)], permanent: bool, empty_only: &std::collections::HashSet<PathBuf>) -> DeleteResult {
    let mut deleted_count = 0usize;
    let mut freed_bytes = 0u64;
    let mut deleted_paths = Vec::new();
    let mut errors = Vec::new();

    if !permanent {
        for (path, size, _) in items {
            if empty_only.contains(path) && !matches!(is_empty_cleanup_directory(path), Ok(true)) {
                errors.push(format!("{}: folder is no longer empty or accessible", path.display()));
                continue;
            }
            match trash::delete(path) {
                Ok(()) => {
                    deleted_count += 1;
                    freed_bytes += *size;
                    deleted_paths.push(path.clone());
                }
                Err(e) => errors.push(format!("{}: {e}", path.display())),
            }
        }
    } else {
        for (path, size, is_dir) in items {
            let res = if empty_only.contains(path) {
                match is_empty_cleanup_directory(path) {
                    Ok(true) => std::fs::remove_dir(path),
                    _ => Err(std::io::Error::other("Folder is no longer empty or accessible")),
                }
            } else if *is_dir {
                std::fs::remove_dir_all(path)
            } else {
                std::fs::remove_file(path)
            };
            match res {
                Ok(()) => {
                    deleted_count += 1;
                    freed_bytes += *size;
                    deleted_paths.push(path.clone());
                }
                Err(e) => errors.push(format!("{}: {e}", path.display())),
            }
        }
    }

    DeleteResult {
        deleted_count,
        freed_bytes,
        deleted_paths,
        errors,
    }
}

pub fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = KB * 1024.0;
    const GB: f64 = MB * 1024.0;
    const TB: f64 = GB * 1024.0;
    let b = bytes as f64;
    if bytes < 1024 {
        format!("{bytes} B")
    } else if b < MB {
        format!("{:.1} KB", b / KB)
    } else if b < GB {
        format!("{:.1} MB", b / MB)
    } else if b < TB {
        format!("{:.2} GB", b / GB)
    } else {
        format!("{:.2} TB", b / TB)
    }
}

#[cfg(windows)]
pub fn is_elevated() -> bool {
    const TOKEN_QUERY: u32 = 0x0008;
    const TOKEN_ELEVATION_CLASS: u32 = 20;

    #[repr(C)]
    struct TokenElevation {
        token_is_elevated: u32,
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn OpenProcessToken(
            process_handle: *mut std::ffi::c_void,
            desired_access: u32,
            token_handle: *mut *mut std::ffi::c_void,
        ) -> i32;
        fn GetTokenInformation(
            token_handle: *mut std::ffi::c_void,
            token_information_class: u32,
            token_information: *mut std::ffi::c_void,
            token_information_length: u32,
            return_length: *mut u32,
        ) -> i32;
    }
    extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn CloseHandle(h_object: isize) -> i32;
    }

    unsafe {
        let mut token: *mut std::ffi::c_void = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) == 0 || token.is_null() {
            return false;
        }
        let mut elevation = TokenElevation {
            token_is_elevated: 0,
        };
        let mut ret_len: u32 = 0;
        let ok = GetTokenInformation(
            token,
            TOKEN_ELEVATION_CLASS,
            &mut elevation as *mut TokenElevation as *mut std::ffi::c_void,
            std::mem::size_of::<TokenElevation>() as u32,
            &mut ret_len,
        );
        CloseHandle(token as isize);
        ok != 0 && elevation.token_is_elevated != 0
    }
}

#[cfg(not(windows))]
pub fn is_elevated() -> bool {
    false
}

#[cfg(windows)]
fn quote_win_arg(arg: &str) -> String {
    let mut out = String::with_capacity(arg.len() + 4);
    out.push('"');
    let mut backslashes = 0usize;
    for ch in arg.chars() {
        if ch == '\\' {
            backslashes += 1;
        } else if ch == '"' {
            for _ in 0..backslashes * 2 + 1 {
                out.push('\\');
            }
            backslashes = 0;
            out.push('"');
        } else {
            for _ in 0..backslashes {
                out.push('\\');
            }
            backslashes = 0;
            out.push(ch);
        }
    }
    for _ in 0..backslashes * 2 {
        out.push('\\');
    }
    out.push('"');
    out
}

#[cfg(windows)]
pub fn relaunch_as_admin(scan_target: Option<&str>) -> Result<(), String> {
    use std::os::windows::ffi::OsStrExt;
    #[link(name = "shell32")]
    extern "system" {
        fn ShellExecuteW(
            hwnd: *mut std::ffi::c_void,
            lp_operation: *const u16,
            lp_file: *const u16,
            lp_parameters: *const u16,
            lp_directory: *const u16,
            n_show_cmd: i32,
        ) -> isize;
    }

    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let op_w: Vec<u16> = "runas\0".encode_utf16().collect();
    let exe_w: Vec<u16> = exe.as_os_str().encode_wide().chain(Some(0)).collect();
    let params_str = match scan_target {
        Some(t) if !t.trim().is_empty() => format!("--gui-scan {}", quote_win_arg(t.trim())),
        _ => String::new(),
    };
    let params_w: Vec<u16> = params_str.encode_utf16().chain(Some(0)).collect();
    let params_ptr = if params_str.is_empty() {
        std::ptr::null()
    } else {
        params_w.as_ptr()
    };

    let res = unsafe {
        ShellExecuteW(
            std::ptr::null_mut(),
            op_w.as_ptr(),
            exe_w.as_ptr(),
            params_ptr,
            std::ptr::null(),
            1,
        )
    };
    if res > 32 {
        Ok(())
    } else if res == 5 || res == 1223 {
        Err("Administrator relaunch was cancelled.".to_string())
    } else {
        Err(format!("Administrator relaunch failed (code {res})."))
    }
}

#[cfg(not(windows))]
pub fn relaunch_as_admin(_scan_target: Option<&str>) -> Result<(), String> {
    Err("Administrator relaunch is only supported on Windows.".to_string())
}

pub struct DiskLimiter {
    bytes_per_sec: AtomicU64,
    next_slot_ns: std::sync::Mutex<u64>,
    epoch: Instant,
}

impl DiskLimiter {
    fn new() -> Self {
        Self {
            bytes_per_sec: AtomicU64::new(0),
            next_slot_ns: std::sync::Mutex::new(0),
            epoch: Instant::now(),
        }
    }

    pub fn set_limit_mbps(&self, mbps: u32) {
        if mbps == 0 || mbps > 1000 {
            self.bytes_per_sec.store(0, Ordering::Relaxed);
        } else {
            self.bytes_per_sec
                .store((mbps as u64).saturating_mul(1024 * 1024), Ordering::Relaxed);
        }
        if let Ok(mut next) = self.next_slot_ns.lock() {
            *next = self.epoch.elapsed().as_nanos() as u64;
        }
    }

    pub fn throttle(&self, bytes: u64) {
        let rate = self.bytes_per_sec.load(Ordering::Relaxed);
        if rate == 0 || bytes == 0 {
            return;
        }
        let now_ns = self.epoch.elapsed().as_nanos() as u64;
        let cost_ns = ((bytes as u128 * 1_000_000_000u128) / (rate as u128)).max(1) as u64;
        let scheduled = {
            let Ok(mut next) = self.next_slot_ns.lock() else {
                return;
            };
            let earliest = now_ns.saturating_sub(150_000_000);
            let s = (*next).max(earliest);
            *next = s.saturating_add(cost_ns);
            s
        };
        if scheduled > now_ns {
            let wait_ns = (scheduled - now_ns).min(2_000_000_000);
            std::thread::sleep(std::time::Duration::from_nanos(wait_ns));
        }
    }
}

pub fn disk_limiter() -> &'static DiskLimiter {
    static LIMITER: std::sync::OnceLock<DiskLimiter> = std::sync::OnceLock::new();
    LIMITER.get_or_init(DiskLimiter::new)
}

static CPU_LIMIT_PCT: AtomicU32 = AtomicU32::new(100);
static RAM_LIMIT_MB: AtomicU32 = AtomicU32::new(2048);

#[cfg(windows)]
fn apply_process_priority(pct: u32) {
    const NORMAL_PRIORITY_CLASS: u32 = 0x0000_0020;
    const IDLE_PRIORITY_CLASS: u32 = 0x0000_0040;
    const BELOW_NORMAL_PRIORITY_CLASS: u32 = 0x0000_4000;
    extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn SetPriorityClass(h_process: *mut std::ffi::c_void, dw_priority_class: u32) -> i32;
    }
    let class = if pct <= 35 {
        IDLE_PRIORITY_CLASS
    } else if pct <= 75 {
        BELOW_NORMAL_PRIORITY_CLASS
    } else {
        NORMAL_PRIORITY_CLASS
    };
    unsafe {
        let _ = SetPriorityClass(GetCurrentProcess(), class);
    }
}

#[cfg(not(windows))]
fn apply_process_priority(_pct: u32) {}

pub fn set_cpu_limit_pct(pct: u32) {
    let clamped = pct.clamp(10, 100);
    CPU_LIMIT_PCT.store(clamped, Ordering::Relaxed);
    apply_process_priority(clamped);
}

pub fn cpu_limit_pct() -> u32 {
    CPU_LIMIT_PCT.load(Ordering::Relaxed).clamp(10, 100)
}

pub fn effective_worker_threads(io_heavy: bool) -> usize {
    let cores = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(4);
    let pct = cpu_limit_pct();
    if pct >= 100 {
        if io_heavy {
            cores.clamp(8, 16)
        } else {
            cores.clamp(1, 32)
        }
    } else {
        let scaled = ((cores as f32) * (pct as f32 / 100.0)).round() as usize;
        scaled.clamp(1, cores.max(1))
    }
}

pub fn run_in_cpu_pool<F, R>(io_heavy: bool, op: F) -> R
where
    F: FnOnce() -> R + Send,
    R: Send,
{
    if cpu_limit_pct() >= 100 {
        return op();
    }
    let threads = effective_worker_threads(io_heavy);
    match rayon::ThreadPoolBuilder::new().num_threads(threads).build() {
        Ok(pool) => pool.install(op),
        Err(_) => op(),
    }
}

pub fn set_ram_limit_mb(mb: u32) {
    RAM_LIMIT_MB.store(mb.clamp(128, 2048), Ordering::Relaxed);
}

pub fn ram_limit_mb() -> u32 {
    RAM_LIMIT_MB.load(Ordering::Relaxed).clamp(128, 2048)
}

pub fn effective_treemap_tile_cap() -> usize {
    let mb = ram_limit_mb();
    if mb >= 2048 {
        4000
    } else {
        ((mb as usize * 4000) / 2048).clamp(600, 4000)
    }
}

pub fn effective_tree_row_cap() -> usize {
    let mb = ram_limit_mb();
    if mb >= 2048 {
        2500
    } else {
        ((mb as usize * 2500) / 2048).clamp(350, 2500)
    }
}

#[cfg(test)]
mod cleanup_tests {
    use super::*;
    use std::fs;
    use std::time::{Duration, SystemTime};

    #[test]
    fn cleanup_review_categories_and_empty_revalidation() -> std::io::Result<()> {
        let stamp = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).unwrap().as_nanos();
        let root = std::env::temp_dir().join(format!("quota-cleanup-test-{stamp}"));
        fs::create_dir_all(root.join("project/target/nested"))?;
        fs::create_dir_all(root.join("project/node_modules"))?;
        fs::create_dir_all(root.join("Downloads"))?;
        fs::create_dir_all(root.join("Users/Example/AppData/Local/Browser/Cache"))?;
        fs::create_dir_all(root.join("project/dist"))?;
        fs::create_dir_all(root.join("Program Files (x86)/Steam/steamapps/shadercache"))?;
        fs::create_dir_all(root.join("Program Files (x86)/Steam/steamapps/common/Game"))?;
        fs::create_dir_all(root.join("empty"))?;
        fs::create_dir_all(root.join("not-empty"))?;
        fs::create_dir_all(root.join("Windows"))?;
        let result = (|| -> std::io::Result<()> {
            fs::write(root.join("project/Cargo.toml"), b"project")?;
            fs::write(root.join("project/package.json"), b"{}")?;
            fs::write(root.join("project/dist/bundle.js"), b"generated")?;
            fs::write(root.join("Users/Example/AppData/Local/Browser/Cache/cache.bin"), b"cache")?;
            fs::write(root.join("backup.bak"), b"backup")?;
            fs::write(root.join("application.log"), b"log")?;
            fs::write(root.join("Program Files (x86)/Steam/steamapps/shadercache/cache.bin"), b"shader")?;
            fs::write(root.join("Program Files (x86)/Steam/steamapps/common/Game/game.bin"), b"game")?;
            fs::write(root.join("project/target/nested/output.bin"), b"data")?;
            fs::write(root.join("project/node_modules/library.js"), b"data")?;
            fs::write(root.join("Downloads/setup.exe"), b"installer")?;
            fs::write(root.join("Downloads/report.pdf"), b"first")?;
            fs::write(root.join("Downloads/report (2).pdf"), b"second")?;
            fs::write(root.join("Downloads/alone (3).pdf"), b"alone")?;
            fs::write(root.join("old.txt"), b"old")?;
            fs::OpenOptions::new().write(true).open(root.join("old.txt"))?.set_times(fs::FileTimes::new().set_modified(SystemTime::now() - Duration::from_secs(400 * 86400)))?;
            fs::write(root.join("not-empty/file"), b"")?;
            fs::write(root.join("Windows/test.tmp"), b"protected")?;
            let report = scan_path(&root, &ScanCounters::new());
            let cancelled = AtomicBool::new(false);
            let find = |kind| find_cleanup_candidates(&report, kind, 0, 365, &cancelled).unwrap();
            let names = |result: &CleanupResult| result.rows.iter().map(|row| report.node_name(row.id)).collect::<Vec<_>>();
            assert_eq!(names(&find(CleanupKind::Suggestions)), vec!["setup.exe"]);
            let dev = find(CleanupKind::Developer);
            assert_eq!(dev.rows.len(), 3);
            assert!(names(&dev).contains(&"target"));
            assert!(names(&dev).contains(&"node_modules"));
            assert_eq!(dev.bytes, 17);
            assert!(names(&dev).contains(&"dist"));
            assert_eq!(find(CleanupKind::Downloads).rows.len(), 4);
            assert_eq!(names(&find(CleanupKind::Backups)), vec!["backup.bak"]);
            assert_eq!(names(&find(CleanupKind::Caches)), vec!["shadercache", "Cache"]);
            assert_eq!(names(&find(CleanupKind::Logs)), vec!["application.log"]);
            assert!(is_protected_system_path(Path::new(r"C:\Windows\System32\kernel32.dll")).is_some());
            assert!(is_protected_system_path(Path::new(r"C:\Windows\explorer.exe")).is_some());
            assert!(is_protected_system_path(Path::new(r"C:\DumpStack.log.tmp")).is_some());
            assert!(is_protected_system_path(Path::new(r"C:\Users\Example\WindowsProject\docs.txt")).is_none());
            assert_eq!(names(&find(CleanupKind::OldFiles)), vec!["old.txt"]);
            assert_eq!(names(&find(CleanupKind::SimilarNames)), vec!["report (2).pdf"]);
            let empty = find(CleanupKind::EmptyFolders);
            assert_eq!(names(&empty), vec!["empty"]);
            let empty_path = root.join("empty");
            fs::write(empty_path.join("new.txt"), b"keep")?;
            let guarded = std::collections::HashSet::from([empty_path.clone()]);
            let deletion = delete_targets(&[(empty_path.clone(), 0, true)], true, &guarded);
            assert_eq!(deletion.deleted_count, 0);
            assert!(empty_path.join("new.txt").exists());
            cancelled.store(true, Ordering::Relaxed);
            assert!(find_cleanup_candidates(&report, CleanupKind::Suggestions, 0, 365, &cancelled).is_none());
            Ok(())
        })();
        fs::remove_dir_all(root)?;
        result
    }
}
###__QUOTA_FILE_END:src/scanner.rs
###__QUOTA_FILE_BEGIN:src/treemap.rs
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::ScanReport;
use eframe::egui::{Color32, Pos2, Rect};
use std::collections::BinaryHeap;

#[derive(Clone, Debug)]
pub struct TreemapTile {
    pub node_id: u32,
    pub rect: Rect,
    pub color: Color32,
    #[allow(dead_code)]
    pub depth: u16,
    #[allow(dead_code)]
    pub is_dir: bool,
    pub is_aggregate: bool,
    pub hidden_count: u32,
    pub hidden_bytes: u64,
}

pub const PROTECTED_COLOR: Color32 = Color32::from_rgb(190, 44, 49);
const VIDEO_COLOR: Color32 = Color32::from_rgb(169, 65, 141);
const OTHER_COLOR: Color32 = Color32::from_rgb(88, 90, 99);

pub const CATEGORY_LEGEND: [(&str, Color32); 9] = [
    ("Protected system", PROTECTED_COLOR),
    ("Video", VIDEO_COLOR),
    ("Archive / ISO", Color32::from_rgb(184, 123, 36)),
    ("Binary / App", Color32::from_rgb(47, 104, 189)),
    ("Code / Build", Color32::from_rgb(27, 140, 98)),
    ("Image", Color32::from_rgb(110, 73, 184)),
    ("Audio", Color32::from_rgb(22, 135, 156)),
    ("Data / Doc", Color32::from_rgb(75, 91, 112)),
    ("Other", OTHER_COLOR),
];

pub fn category_color(ext: &str) -> Color32 {
    if ext.eq_ignore_ascii_case("mp4")
        || ext.eq_ignore_ascii_case("mkv")
        || ext.eq_ignore_ascii_case("avi")
        || ext.eq_ignore_ascii_case("mov")
        || ext.eq_ignore_ascii_case("webm")
        || ext.eq_ignore_ascii_case("wmv")
        || ext.eq_ignore_ascii_case("flv")
        || ext.eq_ignore_ascii_case("m4v")
    {
        return VIDEO_COLOR;
    }
    if ext.eq_ignore_ascii_case("zip")
        || ext.eq_ignore_ascii_case("7z")
        || ext.eq_ignore_ascii_case("rar")
        || ext.eq_ignore_ascii_case("tar")
        || ext.eq_ignore_ascii_case("gz")
        || ext.eq_ignore_ascii_case("xz")
        || ext.eq_ignore_ascii_case("zst")
        || ext.eq_ignore_ascii_case("iso")
        || ext.eq_ignore_ascii_case("img")
        || ext.eq_ignore_ascii_case("vhd")
        || ext.eq_ignore_ascii_case("vhdx")
        || ext.eq_ignore_ascii_case("vmdk")
    {
        return Color32::from_rgb(184, 123, 36);
    }
    if ext.eq_ignore_ascii_case("exe")
        || ext.eq_ignore_ascii_case("dll")
        || ext.eq_ignore_ascii_case("msi")
        || ext.eq_ignore_ascii_case("sys")
        || ext.eq_ignore_ascii_case("bin")
        || ext.eq_ignore_ascii_case("so")
        || ext.eq_ignore_ascii_case("dylib")
        || ext.eq_ignore_ascii_case("appx")
        || ext.eq_ignore_ascii_case("msix")
    {
        return Color32::from_rgb(47, 104, 189);
    }
    if ext.eq_ignore_ascii_case("rs")
        || ext.eq_ignore_ascii_case("ts")
        || ext.eq_ignore_ascii_case("tsx")
        || ext.eq_ignore_ascii_case("js")
        || ext.eq_ignore_ascii_case("jsx")
        || ext.eq_ignore_ascii_case("py")
        || ext.eq_ignore_ascii_case("c")
        || ext.eq_ignore_ascii_case("cpp")
        || ext.eq_ignore_ascii_case("h")
        || ext.eq_ignore_ascii_case("hpp")
        || ext.eq_ignore_ascii_case("go")
        || ext.eq_ignore_ascii_case("java")
        || ext.eq_ignore_ascii_case("cs")
        || ext.eq_ignore_ascii_case("rlib")
        || ext.eq_ignore_ascii_case("pdb")
        || ext.eq_ignore_ascii_case("obj")
        || ext.eq_ignore_ascii_case("lib")
        || ext.eq_ignore_ascii_case("wasm")
    {
        return Color32::from_rgb(27, 140, 98);
    }
    if ext.eq_ignore_ascii_case("png")
        || ext.eq_ignore_ascii_case("jpg")
        || ext.eq_ignore_ascii_case("jpeg")
        || ext.eq_ignore_ascii_case("webp")
        || ext.eq_ignore_ascii_case("gif")
        || ext.eq_ignore_ascii_case("bmp")
        || ext.eq_ignore_ascii_case("psd")
        || ext.eq_ignore_ascii_case("svg")
        || ext.eq_ignore_ascii_case("raw")
        || ext.eq_ignore_ascii_case("tiff")
        || ext.eq_ignore_ascii_case("heic")
    {
        return Color32::from_rgb(110, 73, 184);
    }
    if ext.eq_ignore_ascii_case("mp3")
        || ext.eq_ignore_ascii_case("wav")
        || ext.eq_ignore_ascii_case("flac")
        || ext.eq_ignore_ascii_case("ogg")
        || ext.eq_ignore_ascii_case("aac")
        || ext.eq_ignore_ascii_case("m4a")
        || ext.eq_ignore_ascii_case("opus")
    {
        return Color32::from_rgb(22, 135, 156);
    }
    if ext.eq_ignore_ascii_case("pdf")
        || ext.eq_ignore_ascii_case("doc")
        || ext.eq_ignore_ascii_case("docx")
        || ext.eq_ignore_ascii_case("xls")
        || ext.eq_ignore_ascii_case("xlsx")
        || ext.eq_ignore_ascii_case("ppt")
        || ext.eq_ignore_ascii_case("pptx")
        || ext.eq_ignore_ascii_case("csv")
        || ext.eq_ignore_ascii_case("json")
        || ext.eq_ignore_ascii_case("xml")
        || ext.eq_ignore_ascii_case("db")
        || ext.eq_ignore_ascii_case("sqlite")
        || ext.eq_ignore_ascii_case("sqlite3")
        || ext.eq_ignore_ascii_case("log")
        || ext.eq_ignore_ascii_case("txt")
        || ext.eq_ignore_ascii_case("md")
        || ext.eq_ignore_ascii_case("pak")
    {
        return Color32::from_rgb(75, 91, 112);
    }
    OTHER_COLOR
}

pub fn category_name(ext: &str) -> &'static str {
    if ext.eq_ignore_ascii_case("mp4")
        || ext.eq_ignore_ascii_case("mkv")
        || ext.eq_ignore_ascii_case("avi")
        || ext.eq_ignore_ascii_case("mov")
        || ext.eq_ignore_ascii_case("webm")
        || ext.eq_ignore_ascii_case("wmv")
        || ext.eq_ignore_ascii_case("flv")
        || ext.eq_ignore_ascii_case("m4v")
    {
        return "Video";
    }
    if ext.eq_ignore_ascii_case("zip")
        || ext.eq_ignore_ascii_case("7z")
        || ext.eq_ignore_ascii_case("rar")
        || ext.eq_ignore_ascii_case("tar")
        || ext.eq_ignore_ascii_case("gz")
        || ext.eq_ignore_ascii_case("xz")
        || ext.eq_ignore_ascii_case("zst")
        || ext.eq_ignore_ascii_case("iso")
        || ext.eq_ignore_ascii_case("img")
        || ext.eq_ignore_ascii_case("vhd")
        || ext.eq_ignore_ascii_case("vhdx")
        || ext.eq_ignore_ascii_case("vmdk")
    {
        return "Archive / Image";
    }
    if ext.eq_ignore_ascii_case("exe")
        || ext.eq_ignore_ascii_case("dll")
        || ext.eq_ignore_ascii_case("msi")
        || ext.eq_ignore_ascii_case("sys")
        || ext.eq_ignore_ascii_case("bin")
        || ext.eq_ignore_ascii_case("so")
        || ext.eq_ignore_ascii_case("dylib")
        || ext.eq_ignore_ascii_case("appx")
        || ext.eq_ignore_ascii_case("msix")
    {
        return "Binary / Library";
    }
    if ext.eq_ignore_ascii_case("rs")
        || ext.eq_ignore_ascii_case("ts")
        || ext.eq_ignore_ascii_case("tsx")
        || ext.eq_ignore_ascii_case("js")
        || ext.eq_ignore_ascii_case("jsx")
        || ext.eq_ignore_ascii_case("py")
        || ext.eq_ignore_ascii_case("c")
        || ext.eq_ignore_ascii_case("cpp")
        || ext.eq_ignore_ascii_case("h")
        || ext.eq_ignore_ascii_case("hpp")
        || ext.eq_ignore_ascii_case("go")
        || ext.eq_ignore_ascii_case("java")
        || ext.eq_ignore_ascii_case("cs")
        || ext.eq_ignore_ascii_case("rlib")
        || ext.eq_ignore_ascii_case("pdb")
        || ext.eq_ignore_ascii_case("obj")
        || ext.eq_ignore_ascii_case("lib")
        || ext.eq_ignore_ascii_case("wasm")
    {
        return "Code / Build";
    }
    if ext.eq_ignore_ascii_case("png")
        || ext.eq_ignore_ascii_case("jpg")
        || ext.eq_ignore_ascii_case("jpeg")
        || ext.eq_ignore_ascii_case("webp")
        || ext.eq_ignore_ascii_case("gif")
        || ext.eq_ignore_ascii_case("bmp")
        || ext.eq_ignore_ascii_case("psd")
        || ext.eq_ignore_ascii_case("svg")
        || ext.eq_ignore_ascii_case("raw")
        || ext.eq_ignore_ascii_case("tiff")
        || ext.eq_ignore_ascii_case("heic")
    {
        return "Image";
    }
    if ext.eq_ignore_ascii_case("mp3")
        || ext.eq_ignore_ascii_case("wav")
        || ext.eq_ignore_ascii_case("flac")
        || ext.eq_ignore_ascii_case("ogg")
        || ext.eq_ignore_ascii_case("aac")
        || ext.eq_ignore_ascii_case("m4a")
        || ext.eq_ignore_ascii_case("opus")
    {
        return "Audio";
    }
    if ext.eq_ignore_ascii_case("pdf")
        || ext.eq_ignore_ascii_case("doc")
        || ext.eq_ignore_ascii_case("docx")
        || ext.eq_ignore_ascii_case("xls")
        || ext.eq_ignore_ascii_case("xlsx")
        || ext.eq_ignore_ascii_case("ppt")
        || ext.eq_ignore_ascii_case("pptx")
        || ext.eq_ignore_ascii_case("csv")
        || ext.eq_ignore_ascii_case("json")
        || ext.eq_ignore_ascii_case("xml")
        || ext.eq_ignore_ascii_case("db")
        || ext.eq_ignore_ascii_case("sqlite")
        || ext.eq_ignore_ascii_case("sqlite3")
        || ext.eq_ignore_ascii_case("log")
        || ext.eq_ignore_ascii_case("txt")
        || ext.eq_ignore_ascii_case("md")
        || ext.eq_ignore_ascii_case("pak")
    {
        return "Document / Data";
    }
    "Other"
}

#[allow(dead_code)]
pub fn compute_treemap(report: &ScanReport, root_id: u32, bounds: Rect) -> Vec<TreemapTile> {
    compute_treemap_viewport(report, root_id, bounds, bounds, 32)
}

#[allow(dead_code)]
pub fn compute_treemap_viewport(
    report: &ScanReport,
    root_id: u32,
    virtual_bounds: Rect,
    viewport_clip: Rect,
    max_depth: usize,
) -> Vec<TreemapTile> {
    compute_treemap_viewport_f64(
        report,
        root_id,
        virtual_bounds.min.x as f64,
        virtual_bounds.min.y as f64,
        virtual_bounds.width() as f64,
        virtual_bounds.height() as f64,
        viewport_clip,
        max_depth,
    )
}

pub fn compute_treemap_viewport_f64(
    report: &ScanReport,
    root_id: u32,
    v_min_x: f64,
    v_min_y: f64,
    v_w: f64,
    v_h: f64,
    viewport_clip: Rect,
    max_depth: usize,
) -> Vec<TreemapTile> {
    let mut out = Vec::with_capacity(512);
    let v_bounds = DRect::from_min_size(v_min_x, v_min_y, v_w, v_h);
    let clip = DRect::from_rect(viewport_clip);
    if v_bounds.width() < 4.0 || v_bounds.height() < 4.0 || !v_bounds.intersects(&clip) {
        return out;
    }
    let Some(root_node) = report.nodes.get(root_id as usize) else {
        return out;
    };
    if root_node.size == 0 {
        return out;
    }

    let max_tiles = crate::scanner::effective_treemap_tile_cap().max(128);
    let depth_cap = max_depth.max(24);
    let mut pq = BinaryHeap::with_capacity(256);
    pq.push(PendingFolder {
        vis_area: v_bounds.visible_area(&clip),
        node_id: root_id,
        rect: v_bounds,
        depth: 0,
    });

    let mut items_buf: Vec<(u32, u64)> = Vec::with_capacity(128);
    let mut placed_buf: Vec<PlacedRegion> = Vec::with_capacity(128);

    while let Some(folder) = pq.pop() {
        let planned = out.len() + pq.len();
        let remaining_budget = max_tiles.saturating_sub(planned);
        if remaining_budget < 2
            || !should_subdivide(report, folder.node_id, folder.rect, &clip, folder.depth, depth_cap)
        {
            push_node_tile(report, folder.node_id, folder.rect, &clip, folder.depth, &mut out);
            continue;
        }

        items_buf.clear();
        let mut prev_sz = u64::MAX;
        let mut sorted_desc = true;
        for &cid in report.node_children(folder.node_id) {
            let child = &report.nodes[cid as usize];
            if child.size > 0 {
                if child.size > prev_sz {
                    sorted_desc = false;
                }
                prev_sz = child.size;
                items_buf.push((cid, child.size));
            }
        }
        if items_buf.is_empty() {
            push_node_tile(report, folder.node_id, folder.rect, &clip, folder.depth, &mut out);
            continue;
        }
        if !sorted_desc {
            items_buf.sort_unstable_by(|a, b| b.1.cmp(&a.1));
        }

        let per_node_cap = if pq.is_empty() {
            remaining_budget
        } else {
            ((remaining_budget * 2) / 3).max(48).min(remaining_budget)
        };

        placed_buf.clear();
        squarify_exact(&items_buf, folder.rect, &clip, per_node_cap, &mut placed_buf);

        if placed_buf.is_empty() {
            push_node_tile(report, folder.node_id, folder.rect, &clip, folder.depth, &mut out);
            continue;
        }

        let child_depth = folder.depth + 1;
        for region in placed_buf.drain(..) {
            if !region.rect.intersects(&clip) {
                continue;
            }
            if region.agg_count > 0 {
                let color = dominant_dir_color(report, folder.node_id);
                out.push(TreemapTile {
                    node_id: folder.node_id,
                    rect: region.rect.to_clamped_egui_rect(&clip),
                    color,
                    depth: child_depth.min(u16::MAX as usize) as u16,
                    is_dir: true,
                    is_aggregate: true,
                    hidden_count: region.agg_count,
                    hidden_bytes: region.agg_bytes,
                });
                continue;
            }

            if (out.len() + pq.len()) < max_tiles
                && should_subdivide(report, region.node_id, region.rect, &clip, child_depth, depth_cap)
            {
                pq.push(PendingFolder {
                    vis_area: region.rect.visible_area(&clip),
                    node_id: region.node_id,
                    rect: region.rect,
                    depth: child_depth,
                });
            } else {
                push_node_tile(report, region.node_id, region.rect, &clip, child_depth, &mut out);
            }
        }
    }

    out
}

#[inline]
fn should_subdivide(
    report: &ScanReport,
    node_id: u32,
    rect: DRect,
    clip: &DRect,
    depth: usize,
    depth_cap: usize,
) -> bool {
    let node = &report.nodes[node_id as usize];
    if !node.is_dir || !node.has_children() || node.size == 0 || depth >= depth_cap {
        return false;
    }
    let w = rect.width();
    let h = rect.height();
    if w < 14.0 || h < 14.0 || (w * h) < 280.0 {
        return false;
    }
    let (vw, vh) = rect.visible_size(clip);
    vw >= 3.0 && vh >= 3.0
}

#[inline]
fn push_node_tile(
    report: &ScanReport,
    node_id: u32,
    rect: DRect,
    clip: &DRect,
    depth: usize,
    out: &mut Vec<TreemapTile>,
) {
    if !rect.intersects(clip) || rect.width() < 0.75 || rect.height() < 0.75 {
        return;
    }
    let node = &report.nodes[node_id as usize];
    let color = if node.is_dir {
        dominant_dir_color(report, node_id)
    } else {
        category_color(report.node_ext(node_id))
    };
    out.push(TreemapTile {
        node_id,
        rect: rect.to_clamped_egui_rect(clip),
        color,
        depth: depth.min(u16::MAX as usize) as u16,
        is_dir: node.is_dir,
        is_aggregate: false,
        hidden_count: 0,
        hidden_bytes: 0,
    });
}

#[derive(Clone, Copy)]
struct PendingFolder {
    vis_area: f64,
    node_id: u32,
    rect: DRect,
    depth: usize,
}

impl PartialEq for PendingFolder {
    fn eq(&self, other: &Self) -> bool {
        self.vis_area.to_bits() == other.vis_area.to_bits() && self.node_id == other.node_id
    }
}

impl Eq for PendingFolder {}

impl PartialOrd for PendingFolder {
    fn partial_cmp(&self, other: &Self) -> Option<std::cmp::Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for PendingFolder {
    fn cmp(&self, other: &Self) -> std::cmp::Ordering {
        self.vis_area
            .total_cmp(&other.vis_area)
            .then_with(|| other.node_id.cmp(&self.node_id))
    }
}

#[derive(Clone, Copy)]
struct PlacedRegion {
    node_id: u32,
    rect: DRect,
    agg_count: u32,
    agg_bytes: u64,
}

#[derive(Clone, Copy)]
struct DRect {
    min_x: f64,
    min_y: f64,
    max_x: f64,
    max_y: f64,
}

impl DRect {
    #[inline]
    fn from_min_size(x: f64, y: f64, w: f64, h: f64) -> Self {
        Self {
            min_x: x,
            min_y: y,
            max_x: x + w.max(0.0),
            max_y: y + h.max(0.0),
        }
    }

    #[inline]
    fn from_min_max(min_x: f64, min_y: f64, max_x: f64, max_y: f64) -> Self {
        Self {
            min_x,
            min_y,
            max_x: max_x.max(min_x),
            max_y: max_y.max(min_y),
        }
    }

    #[inline]
    fn from_rect(r: Rect) -> Self {
        Self {
            min_x: r.min.x as f64,
            min_y: r.min.y as f64,
            max_x: r.max.x as f64,
            max_y: r.max.y as f64,
        }
    }

    #[inline]
    fn width(&self) -> f64 {
        (self.max_x - self.min_x).max(0.0)
    }

    #[inline]
    fn height(&self) -> f64 {
        (self.max_y - self.min_y).max(0.0)
    }

    #[inline]
    fn intersects(&self, other: &Self) -> bool {
        self.max_x > other.min_x
            && self.min_x < other.max_x
            && self.max_y > other.min_y
            && self.min_y < other.max_y
    }

    #[inline]
    fn visible_size(&self, clip: &Self) -> (f64, f64) {
        let w = (self.max_x.min(clip.max_x) - self.min_x.max(clip.min_x)).max(0.0);
        let h = (self.max_y.min(clip.max_y) - self.min_y.max(clip.min_y)).max(0.0);
        (w, h)
    }

    #[inline]
    fn visible_area(&self, clip: &Self) -> f64 {
        let (w, h) = self.visible_size(clip);
        w * h
    }

    #[inline]
    fn to_clamped_egui_rect(&self, clip: &Self) -> Rect {
        let pad = 64.0_f64;
        let x1 = self.min_x.max(clip.min_x - pad).min(clip.max_x + pad);
        let y1 = self.min_y.max(clip.min_y - pad).min(clip.max_y + pad);
        let x2 = self.max_x.max(clip.min_x - pad).min(clip.max_x + pad);
        let y2 = self.max_y.max(clip.min_y - pad).min(clip.max_y + pad);
        Rect::from_min_max(
            Pos2::new(x1 as f32, y1 as f32),
            Pos2::new(x2.max(x1) as f32, y2.max(y1) as f32),
        )
    }
}

fn dominant_dir_color(report: &ScanReport, dir_id: u32) -> Color32 {
    let mut cur = dir_id;
    for _ in 0..4 {
        let Some(&first) = report.node_children(cur).first() else {
            break;
        };
        if !report.nodes[first as usize].is_dir {
            return category_color(report.node_ext(first));
        }
        cur = first;
    }
    Color32::from_rgb(94, 102, 118)
}

fn squarify_exact(
    items: &[(u32, u64)],
    bounds: DRect,
    clip: &DRect,
    max_regions: usize,
    out: &mut Vec<PlacedRegion>,
) {
    let mut remaining_bytes: u64 = items.iter().map(|(_, v)| *v).sum();
    if remaining_bytes == 0 || !bounds.intersects(clip) || max_regions == 0 {
        return;
    }

    let mut cur_rect = bounds;
    let mut idx = 0usize;

    while idx < items.len() && cur_rect.intersects(clip) {
        let rw = cur_rect.width();
        let rh = cur_rect.height();
        if rw < 0.75 || rh < 0.75 {
            break;
        }

        let remaining_count = items.len() - idx;
        if out.len() + 1 >= max_regions
            || (remaining_count > 1 && (rw < 3.0 || rh < 3.0))
        {
            out.push(PlacedRegion {
                node_id: 0,
                rect: cur_rect,
                agg_count: remaining_count as u32,
                agg_bytes: remaining_bytes,
            });
            break;
        }

        let scale = (rw * rh) / (remaining_bytes as f64);
        if scale <= 0.0 || !scale.is_finite() {
            break;
        }

        let short_side = rw.min(rh);
        let width_squared = short_side * short_side;
        let row_start = idx;
        let mut row_area = 0.0;
        let mut row_bytes: u64 = 0;
        let mut min_area = f64::INFINITY;
        let mut max_area = 0.0_f64;
        let mut best_ratio = f64::INFINITY;

        while idx < items.len() {
            let w_bytes = items[idx].1;
            let area = (w_bytes as f64) * scale;
            let sum = row_area + area;
            let smallest = min_area.min(area);
            let largest = max_area.max(area);
            let sum_squared = sum * sum;
            let ratio = ((width_squared * largest) / sum_squared)
                .max(sum_squared / (width_squared * smallest.max(1e-18)));
            if idx > row_start && ratio > best_ratio {
                break;
            }
            row_area = sum;
            row_bytes = row_bytes.saturating_add(w_bytes);
            min_area = smallest;
            max_area = largest;
            best_ratio = ratio;
            idx += 1;
        }

        let horizontal_split = rw >= rh;
        let span = if horizontal_split { rh } else { rw };
        let thickness = if span > 0.0 {
            (row_area / span).min(if horizontal_split { rw } else { rh })
        } else {
            0.0
        };

        let (row_rect, next_rect) = if horizontal_split {
            let split_x = (cur_rect.min_x + thickness).min(cur_rect.max_x);
            (
                DRect::from_min_max(cur_rect.min_x, cur_rect.min_y, split_x, cur_rect.max_y),
                DRect::from_min_max(split_x, cur_rect.min_y, cur_rect.max_x, cur_rect.max_y),
            )
        } else {
            let split_y = (cur_rect.min_y + thickness).min(cur_rect.max_y);
            (
                DRect::from_min_max(cur_rect.min_x, cur_rect.min_y, cur_rect.max_x, split_y),
                DRect::from_min_max(cur_rect.min_x, split_y, cur_rect.max_x, cur_rect.max_y),
            )
        };

        if row_rect.intersects(clip) {
            let tail_count = items.len() - row_start;
            if tail_count > 1 && thickness < 3.0 {
                out.push(PlacedRegion {
                    node_id: 0,
                    rect: cur_rect,
                    agg_count: tail_count as u32,
                    agg_bytes: remaining_bytes,
                });
                break;
            }

            let row_end_edge = if horizontal_split {
                row_rect.max_y
            } else {
                row_rect.max_x
            };
            let mut cursor = if horizontal_split {
                row_rect.min_y
            } else {
                row_rect.min_x
            };
            let mut row_rem_bytes = row_bytes;

            for k in row_start..idx {
                let (cid, weight) = items[k];
                let items_left_in_row = idx - k;
                let len = if thickness > 0.0 {
                    ((weight as f64) * scale) / thickness
                } else {
                    0.0
                };

                if items_left_in_row > 1
                    && (len < 3.0 || out.len() + 1 >= max_regions)
                {
                    let tail_rect = if horizontal_split {
                        DRect::from_min_max(row_rect.min_x, cursor, row_rect.max_x, row_end_edge)
                    } else {
                        DRect::from_min_max(cursor, row_rect.min_y, row_end_edge, row_rect.max_y)
                    };
                    if tail_rect.intersects(clip)
                        && tail_rect.width() >= 0.75
                        && tail_rect.height() >= 0.75
                    {
                        out.push(PlacedRegion {
                            node_id: 0,
                            rect: tail_rect,
                            agg_count: items_left_in_row as u32,
                            agg_bytes: row_rem_bytes,
                        });
                    }
                    break;
                }

                let next_edge = if k + 1 == idx {
                    row_end_edge
                } else {
                    (cursor + len).min(row_end_edge)
                };
                let tile_rect = if horizontal_split {
                    DRect::from_min_max(row_rect.min_x, cursor, row_rect.max_x, next_edge)
                } else {
                    DRect::from_min_max(cursor, row_rect.min_y, next_edge, row_rect.max_y)
                };
                cursor = next_edge;
                row_rem_bytes = row_rem_bytes.saturating_sub(weight);

                if tile_rect.intersects(clip)
                    && tile_rect.width() >= 0.75
                    && tile_rect.height() >= 0.75
                {
                    out.push(PlacedRegion {
                        node_id: cid,
                        rect: tile_rect,
                        agg_count: 0,
                        agg_bytes: 0,
                    });
                }
            }
        }

        remaining_bytes = remaining_bytes.saturating_sub(row_bytes);
        if remaining_bytes == 0 {
            break;
        }
        cur_rect = next_rect;
    }
}
###__QUOTA_FILE_END:src/treemap.rs
###__QUOTA_FILE_BEGIN:src/duplicates.rs
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::scanner::{disk_limiter, ScanReport};
use rayon::prelude::*;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Instant;

#[derive(Clone, Debug)]
pub struct DuplicateGroup {
    pub size: u64,
    pub hash_hex: String,
    pub wasted_bytes: u64,
    pub node_ids: Vec<u32>,
}

#[derive(Clone, Debug)]
pub struct DuplicateReport {
    pub groups: Vec<DuplicateGroup>,
    pub total_wasted_bytes: u64,
    pub hashed_candidates: usize,
    pub duration_ms: u64,
}

#[derive(Default)]
pub struct DuplicateProgress {
    pub cancelled: AtomicBool,
    pub bytes_sampled: AtomicU64,
    pub total_sample_bytes: AtomicU64,
    pub bytes_hashed: AtomicU64,
    pub total_bytes: AtomicU64,
}

const SAMPLE_BYTES: usize = 4096;
const HASH_BUFFER_BYTES: usize = 256 * 1024;

fn partial_hash(path: &Path, size: u64, progress: &DuplicateProgress) -> Option<[u8; 32]> {
    if progress.cancelled.load(Ordering::Relaxed) {
        return None;
    }
    disk_limiter().throttle(16 * 1024);
    let mut file = File::open(path).ok()?;
    if file.metadata().ok()?.len() != size {
        return None;
    }
    let mut hasher = Sha256::new();
    let mut buf = [0u8; SAMPLE_BYTES];
    let sample = size.min(SAMPLE_BYTES as u64);
    file.read_exact(&mut buf[..sample as usize]).ok()?;
    hasher.update(&buf[..sample as usize]);
    progress.bytes_sampled.fetch_add(sample, Ordering::Relaxed);

    // A middle sample rejects same-sized files with matching headers and footers.
    if size >= 3 * sample {
        file.seek(SeekFrom::Start((size - sample) / 2)).ok()?;
        file.read_exact(&mut buf).ok()?;
        hasher.update(buf);
        progress.bytes_sampled.fetch_add(sample, Ordering::Relaxed);
    }
    if size > sample {
        file.seek(SeekFrom::Start(size - sample)).ok()?;
        file.read_exact(&mut buf).ok()?;
        hasher.update(buf);
        progress.bytes_sampled.fetch_add(sample, Ordering::Relaxed);
    }
    hasher.update(size.to_le_bytes());
    Some(hasher.finalize().into())
}

fn full_hash(
    path: &Path,
    size: u64,
    buf: &mut [u8],
    progress: &DuplicateProgress,
) -> Option<[u8; 32]> {
    let cancelled = &progress.cancelled;
    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    let mut file = File::open(path).ok()?;
    let before = file.metadata().ok()?;
    if before.len() != size {
        return None;
    }
    let mut hasher = Sha256::new();
    let limiter = disk_limiter();
    let mut remaining = size;
    while remaining > 0 {
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        let len = remaining.min(buf.len() as u64) as usize;
        limiter.throttle(len as u64);
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        file.read_exact(&mut buf[..len]).ok()?;
        hasher.update(&buf[..len]);
        remaining -= len as u64;
        progress
            .bytes_hashed
            .fetch_add(len as u64, Ordering::Relaxed);
    }
    let after = file.metadata().ok()?;
    if after.len() != size || after.modified().ok() != before.modified().ok() {
        return None;
    }
    Some(hasher.finalize().into())
}

fn to_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut s = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        s.push(HEX[(b >> 4) as usize] as char);
        s.push(HEX[(b & 0xf) as usize] as char);
    }
    s
}

pub fn find_duplicates(report: &ScanReport, min_bytes: u64) -> DuplicateReport {
    find_duplicates_cancellable(report, min_bytes, &[], &DuplicateProgress::default())
        .expect("CLI duplicate checks cannot be cancelled")
}

pub fn find_duplicates_cancellable(
    report: &ScanReport,
    min_bytes: u64,
    excluded_folders: &[PathBuf],
    progress: &DuplicateProgress,
) -> Option<DuplicateReport> {
    let started = Instant::now();
    let cancelled = &progress.cancelled;
    let mut stack: Vec<_> = excluded_folders
        .iter()
        .filter_map(|path| report.excluded_folder_id(path))
        .collect();
    let mut excluded = if stack.is_empty() {
        Vec::new()
    } else {
        vec![false; report.nodes.len()]
    };
    while let Some(id) = stack.pop() {
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        if !std::mem::replace(&mut excluded[id as usize], true) {
            stack.extend_from_slice(report.node_children(id));
        }
    }
    let mut first_by_size = HashMap::new();
    let mut size_candidates = Vec::new();
    for &fid in &report.largest_files {
        if cancelled.load(Ordering::Relaxed) {
            return None;
        }
        let node = &report.nodes[fid as usize];
        if node.parent == crate::scanner::NO_PARENT
            || node.size < min_bytes
            || node.size == 0
            || excluded.get(fid as usize).copied().unwrap_or(false)
        {
            continue;
        }
        match first_by_size.entry(node.size) {
            std::collections::hash_map::Entry::Vacant(entry) => {
                entry.insert(Some(fid));
            }
            std::collections::hash_map::Entry::Occupied(mut entry) => {
                if let Some(first) = entry.get_mut().take() {
                    size_candidates.push((first, node.size));
                }
                size_candidates.push((fid, node.size));
            }
        }
    }
    drop(first_by_size);
    size_candidates.sort_unstable_by_key(|&(fid, _)| fid);

    let total_sample_bytes = size_candidates.iter().fold(0u64, |total, &(_, size)| {
        let sample = size.min(SAMPLE_BYTES as u64);
        let reads = 1 + u64::from(size > sample) + u64::from(size >= 3 * sample);
        total.saturating_add(sample * reads)
    });
    progress
        .total_sample_bytes
        .store(total_sample_bytes, Ordering::Relaxed);

    let partial_hashed: Vec<(u32, u64, [u8; 32])> = crate::scanner::run_in_cpu_pool(false, || {
        size_candidates
            .par_iter()
            .with_min_len(8)
            .map(|&(fid, sz)| {
                if cancelled.load(Ordering::Relaxed) {
                    return None;
                }
                let path = report.node_path(fid);
                Some(partial_hash(&path, sz, progress).map(|hash| (fid, sz, hash)))
            })
            .while_some()
            .flatten_iter()
            .collect()
    });

    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    let mut by_partial: HashMap<(u64, [u8; 32]), Vec<u32>> = HashMap::new();
    for (fid, sz, ph) in partial_hashed {
        by_partial.entry((sz, ph)).or_default().push(fid);
    }

    let mut full_candidates: Vec<(u32, u64)> = by_partial
        .into_iter()
        .filter(|(_, ids)| ids.len() >= 2)
        .flat_map(|((sz, _), ids)| ids.into_iter().map(move |id| (id, sz)))
        .collect();

    // Arena IDs keep siblings close together rather than jumping across folders
    // in hash-table order. Every surviving candidate still gets a full SHA-256.
    full_candidates.sort_unstable_by_key(|&(fid, _)| fid);
    let hashed_candidates = full_candidates.len();
    progress.total_bytes.store(
        full_candidates
            .iter()
            .fold(0u64, |total, &(_, size)| total.saturating_add(size)),
        Ordering::Relaxed,
    );
    let full_hashed: Vec<(u32, u64, [u8; 32])> = crate::scanner::run_in_cpu_pool(false, || {
        full_candidates
            .par_iter()
            .map_init(
                || vec![0; HASH_BUFFER_BYTES],
                |buf, &(fid, sz)| {
                    if cancelled.load(Ordering::Relaxed) {
                        return None;
                    }
                    let path = report.node_path(fid);
                    Some(full_hash(&path, sz, buf, progress).map(|hash| (fid, sz, hash)))
                },
            )
            .while_some()
            .flatten_iter()
            .collect()
    });
    if cancelled.load(Ordering::Relaxed) {
        return None;
    }

    let mut by_full: HashMap<(u64, [u8; 32]), Vec<u32>> = HashMap::new();
    for (fid, sz, fh) in full_hashed {
        by_full.entry((sz, fh)).or_default().push(fid);
    }

    let mut groups: Vec<DuplicateGroup> = by_full
        .into_iter()
        .filter(|(_, ids)| ids.len() >= 2)
        .map(|((size, fh), mut node_ids)| {
            node_ids.sort_unstable();
            let wasted_bytes = size.saturating_mul((node_ids.len() - 1) as u64);
            DuplicateGroup {
                size,
                hash_hex: to_hex(&fh[..8]),
                wasted_bytes,
                node_ids,
            }
        })
        .collect();

    groups.sort_unstable_by(|a, b| b.wasted_bytes.cmp(&a.wasted_bytes));
    let total_wasted_bytes: u64 = groups.iter().map(|g| g.wasted_bytes).sum();

    if cancelled.load(Ordering::Relaxed) {
        return None;
    }
    Some(DuplicateReport {
        groups,
        total_wasted_bytes,
        hashed_candidates,
        duration_ms: started.elapsed().as_millis() as u64,
    })
}
###__QUOTA_FILE_END:src/duplicates.rs
###__QUOTA_FILE_BEGIN:src/gui.rs
// Constant reminder: ALWAYS regenerate and sync build_quota.bat and rust/build_quota.bat whenever any file in rust/ changes.

use crate::duplicates::{find_duplicates_cancellable, DuplicateProgress, DuplicateReport};
use crate::scanner::{
    delete_targets, disk_limiter, effective_tree_row_cap, find_cleanup_candidates, format_bytes,
    CleanupKind, CleanupResult,
    fs_watcher::FsWatcher, is_elevated, is_protected_system_path, list_drives, ram_limit_mb,
    relaunch_as_admin, scan_path, set_cpu_limit_pct, set_ram_limit_mb, DeleteResult, DriveInfo,
    ScanCounters, ScanReport, NO_PARENT,
};
use crate::treemap::{
    category_color, category_name, compute_treemap_viewport_f64, TreemapTile, CATEGORY_LEGEND,
    PROTECTED_COLOR,
};
use eframe::egui::{
    self, Align, Color32, CursorIcon, FontData, FontDefinitions, FontFamily, Pos2, Rect, Rounding,
    Sense, Stroke, Vec2,
};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver};
use std::sync::Arc;
use std::thread;

#[derive(Clone, Copy, PartialEq, Eq)]
enum ViewTab {
    Treemap,
    Extensions,
    LargeFiles,
    Duplicates,
    Cleanup,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum BtnStyle {
    Primary,
    Outline,
    OutlineInvert,
    ActiveOutline,
    Ghost,
}

#[derive(Clone, Copy)]
enum ExportAction {
    TreemapCsv,
    TreemapJson,
    DuplicatesCsv,
    DuplicatesJson,
    CleanupCsv,
    CleanupJson,
}

enum WorkerMsg {
    Scanned(ScanReport),
    Duplicates(Option<DuplicateReport>),
    Deleted(DeleteResult),
    Cleanup(Option<CleanupResult>),
}

struct PendingDelete {
    items: Vec<(PathBuf, u64, bool)>,
    total_bytes: u64,
    protected_warnings: Vec<(String, &'static str)>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum ContextMenuKind {
    Node(u32),
    Workspace,
}

struct ContextMenuState {
    kind: ContextMenuKind,
    pos: Pos2,
    active_index: Option<usize>,
    just_opened: bool,
    screen_size: Vec2,
    last_rect: Option<Rect>,
}

#[derive(Clone)]
enum ContextMenuAction {
    OpenInExplorer(PathBuf),
    CopyFullPath(PathBuf),
    ZoomIntoFolder(u32),
    ZoomToParent(u32),
    HighlightExt(String),
    ClearExtFilter,
    ToggleSelect(u32),
    Rescan,
    BrowseFolder,
    ToggleShowLog,
    ToggleLiveScan,
}

enum ContextMenuItem {
    Separator,
    Action {
        label: String,
        hint: Option<&'static str>,
        checked: bool,
        disabled: bool,
        action: ContextMenuAction,
    },
}

fn clamp_menu_position(x: f32, y: f32, menu_w: f32, menu_h: f32, viewport: Rect) -> Pos2 {
    let margin = 8.0_f32;
    let min_x = viewport.left() + margin;
    let max_x = (viewport.right() - menu_w - margin).max(min_x);
    let raw_x = if x + menu_w + margin > viewport.right() {
        x - menu_w
    } else {
        x
    };
    let min_y = viewport.top() + margin;
    let max_y = (viewport.bottom() - menu_h - margin).max(min_y);
    let raw_y = if y + menu_h + margin > viewport.bottom() {
        y - menu_h
    } else {
        y
    };
    Pos2::new(raw_x.clamp(min_x, max_x), raw_y.clamp(min_y, max_y))
}

fn truncate_menu_label(
    ctx: &egui::Context,
    text: &str,
    font_id: &egui::FontId,
    max_width: f32,
) -> String {
    let fits = |s: &str| {
        ctx.fonts(|f| f.layout_no_wrap(s.to_owned(), font_id.clone(), Color32::WHITE).size().x)
            <= max_width
    };
    if max_width <= 0.0 || fits(text) {
        return text.to_owned();
    }
    let chars: Vec<char> = text.chars().collect();
    if chars.len() <= 3 {
        return text.to_owned();
    }
    let mut lo = 1usize;
    let mut hi = chars.len() - 1;
    let mut best = "...".to_owned();
    while lo <= hi {
        let mid = (lo + hi) / 2;
        let mut candidate: String = chars[..mid].iter().collect();
        candidate.push_str("...");
        if fits(&candidate) {
            best = candidate;
            lo = mid + 1;
        } else if mid == 0 {
            break;
        } else {
            hi = mid - 1;
        }
    }
    best
}

pub struct QuotaApp {
    drives: Vec<DriveInfo>,
    drive_refresh: Option<Receiver<Vec<DriveInfo>>>,
    target_path: String,
    report: Option<Arc<ScanReport>>,
    dup_report: Option<DuplicateReport>,
    cleanup_kind: CleanupKind,
    cleanup_min_mb: u32,
    cleanup_min_days: u32,
    cleanup_result: Option<CleanupResult>,
    cleanup_gen: u64,
    cleanup_cancel: Option<Arc<AtomicBool>>,
    cleanup_empty_selected: HashSet<PathBuf>,
    tab: ViewTab,
    zoom_node_id: u32,
    active_node: Option<u32>,
    scroll_to_node: Option<u32>,
    split_ratio: f32,
    expanded_dirs: HashSet<u32>,
    selected_nodes: HashSet<u32>,
    permanent_delete: bool,
    min_dup_mb: u64,
    search_filter: String,
    ext_filter: Option<String>,
    context_menu: Option<ContextMenuState>,
    pending_delete: Option<PendingDelete>,
    busy: bool,
    busy_label: String,
    counters: Option<Arc<ScanCounters>>,
    duplicate_progress: Option<Arc<DuplicateProgress>>,
    duplicate_exclusions: Vec<PathBuf>,
    duplicates_after_scan: bool,
    rx: Option<Receiver<WorkerMsg>>,
    logs: Vec<String>,
    cached_tiles: Vec<TreemapTile>,
    protected_tiles: HashMap<u32, Option<&'static str>>,
    protected_tiles_gen: u64,
    cached_report_gen: u64,
    cached_ram_cap: u32,
    cached_zoom_id: u32,
    cached_bounds: Rect,
    cached_cam_zoom: f64,
    cached_cam_pan_x: f64,
    cached_cam_pan_y: f64,
    last_cam_zoom_node: u32,
    cam_zoom: f64,
    cam_pan_x: f64,
    cam_pan_y: f64,
    report_gen: u64,
    search_cache_query: String,
    search_cache_zoom: u32,
    search_cache_gen: u64,
    tree_rows: Vec<(u32, usize)>,
    tree_rows_key: Option<(u64, u32, usize)>,
    search_pending: Vec<u32>,
    search_rows: Vec<(u32, usize)>,
    large_files_key: Option<(u64, String)>,
    large_files_cursor: usize,
    large_files_rows: Vec<u32>,
    search_match_ids: HashSet<u32>,
    search_ancestor_ids: HashSet<u32>,
    show_log: bool,
    has_serif: bool,
    title_bar_initialized: bool,
    elevated: bool,
    disk_limit_mbps: u32,
    cpu_limit_pct: u32,
    ram_limit_mb: u32,
    fs_watcher: Option<FsWatcher>,
    live_scan: bool,
}

#[cfg(windows)]
fn reveal_in_explorer(path: &Path) -> Result<(), String> {
    use std::ffi::c_void;
    use std::os::windows::ffi::OsStrExt;

    #[link(name = "ole32")]
    extern "system" {
        fn CoInitializeEx(reserved: *mut c_void, flags: u32) -> i32;
        fn CoUninitialize();
        fn CoTaskMemFree(memory: *mut c_void);
    }
    #[link(name = "shell32")]
    extern "system" {
        fn SHParseDisplayName(name: *const u16, bind_context: *mut c_void,
            pidl: *mut *mut c_void, attributes: u32, result_attributes: *mut u32) -> i32;
        fn SHOpenFolderAndSelectItems(folder: *const c_void, count: u32,
            items: *const *const c_void, flags: u32) -> i32;
    }

    let absolute = std::path::absolute(path).map_err(|err| err.to_string())?;
    let wide: Vec<u16> = absolute.as_os_str().encode_wide().chain(std::iter::once(0)).collect();
    thread::spawn(move || unsafe {
        // Shell selection requires COM initialization. Use a dedicated STA because
        // the GUI thread may already use a different COM apartment.
        let initialized = CoInitializeEx(std::ptr::null_mut(), 2);
        if initialized < 0 {
            return Err(format!("COM initialization failed (0x{:08X})", initialized as u32));
        }
        let mut pidl = std::ptr::null_mut();
        let parsed = SHParseDisplayName(wide.as_ptr(), std::ptr::null_mut(),
            &mut pidl, 0, std::ptr::null_mut());
        let status = if parsed >= 0 && !pidl.is_null() {
            SHOpenFolderAndSelectItems(pidl, 0, std::ptr::null(), 0)
        } else {
            parsed
        };
        if !pidl.is_null() {
            CoTaskMemFree(pidl);
        }
        CoUninitialize();
        if parsed >= 0 && pidl.is_null() {
            Err("Explorer could not resolve the selected path".to_owned())
        } else if parsed < 0 || status < 0 {
            Err(format!("Explorer could not reveal the selected path (0x{:08X})", status as u32))
        } else {
            Ok(())
        }
    }).join().map_err(|_| "Explorer request failed".to_owned())?
}

#[cfg(not(windows))]
fn reveal_in_explorer(path: &Path) -> Result<(), String> {
    let target = if path.is_dir() { path } else { path.parent().unwrap_or(path) };
    std::process::Command::new("xdg-open").arg(target).spawn()
        .map(|_| ()).map_err(|err| err.to_string())
}

fn explorer_log(path: &Path) -> String {
    match reveal_in_explorer(path) {
        Ok(()) => format!("Opened in Explorer: {}", path.display()),
        Err(err) => format!("Could not open {}: {err}", path.display()),
    }
}

const PROTECTED_TEXT: Color32 = Color32::from_rgb(248, 113, 113);

fn protected_node_reason(report: &ScanReport, id: u32) -> Option<&'static str> {
    is_protected_system_path(&report.node_path(id)).filter(|reason| *reason != "Drive root directory")
}

fn system_text_color(report: &ScanReport, id: u32, normal: Color32) -> Color32 {
    if protected_node_reason(report, id).is_some() {
        PROTECTED_TEXT
    } else {
        normal
    }
}

fn node_matches_ext(report: &ScanReport, node_id: u32, ext_lower: &str) -> bool {
    let Some(node) = report.nodes.get(node_id as usize) else {
        return false;
    };
    if !node.is_dir {
        let e = report.node_ext(node_id);
        if ext_lower.is_empty() {
            return e.is_empty();
        }
        return e.eq_ignore_ascii_case(ext_lower);
    }
    let mut stack = vec![node_id];
    let mut visited = 0usize;
    while let Some(id) = stack.pop() {
        visited += 1;
        if visited > 64 {
            break;
        }
        if report.nodes.get(id as usize).is_none() {
            continue;
        }
        for &cid in report.node_children(id) {
            let Some(child) = report.nodes.get(cid as usize) else {
                continue;
            };
            if !child.is_dir {
                let e = report.node_ext(cid);
                if (ext_lower.is_empty() && e.is_empty())
                    || (!ext_lower.is_empty() && e.eq_ignore_ascii_case(ext_lower))
                {
                    return true;
                }
            } else {
                stack.push(cid);
            }
        }
    }
    false
}

fn contains_ignore_case(haystack: &str, needle_lower: &str) -> bool {
    if needle_lower.is_empty() {
        return true;
    }
    if needle_lower.is_ascii() && haystack.is_ascii() {
        let n = needle_lower.as_bytes();
        let h = haystack.as_bytes();
        if n.len() > h.len() {
            return false;
        }
        return h.windows(n.len()).any(|w| w.eq_ignore_ascii_case(n));
    }
    haystack.to_ascii_lowercase().contains(needle_lower)
}

fn node_matches_search(
    report: &ScanReport,
    node_id: u32,
    zoom_id: u32,
    match_ids: &HashSet<u32>,
    ancestor_ids: &HashSet<u32>,
) -> bool {
    if match_ids.contains(&node_id) || ancestor_ids.contains(&node_id) {
        return true;
    }
    let mut cur = report
        .nodes
        .get(node_id as usize)
        .map(|n| n.parent)
        .unwrap_or(NO_PARENT);
    let mut guard = 0usize;
    while cur != NO_PARENT && cur != zoom_id && guard < 128 {
        guard += 1;
        if match_ids.contains(&cur) {
            return true;
        }
        cur = report
            .nodes
            .get(cur as usize)
            .map(|n| n.parent)
            .unwrap_or(NO_PARENT);
    }
    false
}

fn clamp_cam_pan_f64(pan_x: f64, pan_y: f64, avail_size: Vec2, zoom: f64) -> (f64, f64) {
    if zoom <= 1.0 {
        return (0.0, 0.0);
    }
    let min_x = -((avail_size.x as f64) * (zoom - 1.0));
    let min_y = -((avail_size.y as f64) * (zoom - 1.0));
    (pan_x.clamp(min_x, 0.0), pan_y.clamp(min_y, 0.0))
}

#[cfg(windows)]
fn apply_dark_title_bar() {
    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(
            hwnd: *mut std::ffi::c_void,
            dw_attribute: u32,
            pv_attribute: *const i32,
            cb_attribute: u32,
        ) -> i32;
    }
    extern "system" {
        fn GetActiveWindow() -> *mut std::ffi::c_void;
    }
    unsafe {
        let hwnd = GetActiveWindow();
        if !hwnd.is_null() {
            let dark: i32 = 1;
            let _ = DwmSetWindowAttribute(hwnd, 20, &dark, std::mem::size_of::<i32>() as u32);
        }
    }
}

#[cfg(not(windows))]
fn apply_dark_title_bar() {}

#[cfg(windows)]
fn trim_working_set() {
    extern "system" {
        fn GetCurrentProcess() -> *mut std::ffi::c_void;
        fn GetProcessHeap() -> *mut std::ffi::c_void;
        fn HeapCompact(h_heap: *mut std::ffi::c_void, dw_flags: u32) -> usize;
        fn SetProcessWorkingSetSize(
            h_process: *mut std::ffi::c_void,
            dw_minimum_working_set_size: usize,
            dw_maximum_working_set_size: usize,
        ) -> i32;
    }
    unsafe {
        let heap = GetProcessHeap();
        if !heap.is_null() {
            let _ = HeapCompact(heap, 0);
        }
        let _ = SetProcessWorkingSetSize(GetCurrentProcess(), usize::MAX, usize::MAX);
    }
}

#[cfg(not(windows))]
fn trim_working_set() {}

fn split_config_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local).join("Quota").join("layout.cfg");
    }
    std::env::temp_dir().join("quota_layout.cfg")
}

fn load_split_ratio() -> f32 {
    let path = split_config_path();
    if let Ok(text) = std::fs::read_to_string(path) {
        if let Ok(v) = text.trim().parse::<f32>() {
            if v.is_finite() {
                return v.clamp(0.18, 0.78);
            }
        }
    }
    0.40
}

fn save_split_ratio(ratio: f32) {
    let path = split_config_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let _ = std::fs::write(path, format!("{:.4}", ratio.clamp(0.18, 0.78)));
}

#[derive(Clone, Copy)]
struct ResourceSettings {
    disk_limit_mbps: u32,
    cpu_limit_pct: u32,
    ram_limit_mb: u32,
    live_scan: bool,
}

impl Default for ResourceSettings {
    fn default() -> Self {
        Self {
            disk_limit_mbps: 1020,
            cpu_limit_pct: 100,
            ram_limit_mb: 2048,
            live_scan: true,
        }
    }
}

fn duplicate_exclusions_path() -> PathBuf {
    resources_config_path().with_extension("duplicate-folders")
}

fn load_duplicate_exclusions() -> Vec<PathBuf> {
    std::fs::read_to_string(duplicate_exclusions_path())
        .unwrap_or_default()
        .lines()
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .collect()
}

fn legacy_disk_limit_config_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local).join("Quota").join("disk_limit.cfg");
    }
    std::env::temp_dir().join("quota_disk_limit.cfg")
}

fn resources_config_path() -> PathBuf {
    if let Ok(local) = std::env::var("LOCALAPPDATA") {
        return PathBuf::from(local).join("Quota").join("resources.cfg");
    }
    std::env::temp_dir().join("quota_resources.cfg")
}

fn load_resource_settings() -> ResourceSettings {
    let mut cfg = ResourceSettings::default();
    let path = resources_config_path();
    if let Ok(text) = std::fs::read_to_string(&path) {
        for line in text.lines() {
            if let Some((k, v)) = line.split_once('=') {
                if let Ok(num) = v.trim().parse::<u32>() {
                    match k.trim() {
                        "disk_mbps" => cfg.disk_limit_mbps = num.clamp(20, 1020),
                        "cpu_pct" => cfg.cpu_limit_pct = num.clamp(10, 100),
                        "ram_mb" => cfg.ram_limit_mb = num.clamp(128, 2048),
                        "live_scan" => cfg.live_scan = num != 0,
                        _ => {}
                    }
                }
            }
        }
        return cfg;
    }
    if let Ok(text) = std::fs::read_to_string(legacy_disk_limit_config_path()) {
        if let Ok(v) = text.trim().parse::<u32>() {
            cfg.disk_limit_mbps = v.clamp(20, 1020);
        }
    }
    cfg
}

fn save_resource_settings(cfg: ResourceSettings) {
    let path = resources_config_path();
    if let Some(parent) = path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let body = format!(
        "disk_mbps={}\ncpu_pct={}\nram_mb={}\nlive_scan={}\n",
        cfg.disk_limit_mbps.clamp(20, 1020),
        cfg.cpu_limit_pct.clamp(10, 100),
        cfg.ram_limit_mb.clamp(128, 2048),
        u8::from(cfg.live_scan)
    );
    let _ = std::fs::write(path, body);
}

fn csv_escape(s: &str) -> String {
    if s.contains([',', '"', '\n', '\r']) {
        let mut out = String::with_capacity(s.len() + 4);
        out.push('"');
        for ch in s.chars() {
            if ch == '"' {
                out.push('"');
            }
            out.push(ch);
        }
        out.push('"');
        out
    } else {
        s.to_owned()
    }
}

fn json_escape(s: &str) -> String {
    use std::fmt::Write;
    let mut out = String::with_capacity(s.len() + 4);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out
}

fn write_treemap_csv(
    path: &Path,
    report: &ScanReport,
    zoom_id: u32,
    ids: &[u32],
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    writeln!(w, "path,name,type,extension,size_bytes,size_human,percent_of_view,files,dirs")
        .map_err(|e| e.to_string())?;
    let zoom_total = report
        .nodes
        .get(zoom_id as usize)
        .map(|n| n.size.max(1))
        .unwrap_or(1) as f64;
    for &nid in ids {
        let n = &report.nodes[nid as usize];
        let rel = report.node_rel_path(nid);
        let pct = (n.size as f64 / zoom_total) * 100.0;
        let kind = if n.is_dir { "dir" } else { "file" };
        writeln!(
            w,
            "{},{},{},{},{},{},{:.2},{},{}",
            csv_escape(&rel),
            csv_escape(report.node_name(nid)),
            kind,
            csv_escape(report.node_ext(nid)),
            n.size,
            csv_escape(&format_bytes(n.size)),
            pct,
            n.file_count,
            n.dir_count
        )
        .map_err(|e| e.to_string())?;
    }
    w.flush().map_err(|e| e.to_string())?;
    Ok(ids.len())
}

fn write_treemap_json(
    path: &Path,
    report: &ScanReport,
    zoom_id: u32,
    ids: &[u32],
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    let zoom_node = report.nodes.get(zoom_id as usize);
    let zoom_total = zoom_node.map(|n| n.size).unwrap_or(0);
    let zoom_denom = zoom_total.max(1) as f64;
    let view_path = report.node_rel_path(zoom_id);

    writeln!(
        w,
        "{{\n  \"root\": \"{}\",\n  \"view_path\": \"{}\",\n  \"view_total_bytes\": {},\n  \"exported_count\": {},\n  \"items\": [",
        json_escape(&report.root.display().to_string()),
        json_escape(&view_path),
        zoom_total,
        ids.len()
    )
    .map_err(|e| e.to_string())?;

    for (idx, &nid) in ids.iter().enumerate() {
        let n = &report.nodes[nid as usize];
        let rel = report.node_rel_path(nid);
        let pct = (n.size as f64 / zoom_denom) * 100.0;
        let kind = if n.is_dir { "dir" } else { "file" };
        let comma = if idx + 1 < ids.len() { "," } else { "" };
        writeln!(
            w,
            "    {{\"path\":\"{}\",\"name\":\"{}\",\"type\":\"{}\",\"ext\":\"{}\",\"size_bytes\":{},\"size_human\":\"{}\",\"percent\":{:.2},\"files\":{},\"dirs\":{}}}{}",
            json_escape(&rel),
            json_escape(report.node_name(nid)),
            kind,
            json_escape(report.node_ext(nid)),
            n.size,
            json_escape(&format_bytes(n.size)),
            pct,
            n.file_count,
            n.dir_count,
            comma
        )
        .map_err(|e| e.to_string())?;
    }
    writeln!(w, "  ]\n}}").map_err(|e| e.to_string())?;
    w.flush().map_err(|e| e.to_string())?;
    Ok(ids.len())
}

fn write_duplicates_csv(
    path: &Path,
    report: &ScanReport,
    dup: &DuplicateReport,
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    writeln!(
        w,
        "group_id,sha256_prefix,copies,size_bytes,size_human,wasted_bytes,wasted_human,role,path"
    )
    .map_err(|e| e.to_string())?;
    let mut rows = 0usize;
    for (gidx, g) in dup.groups.iter().enumerate() {
        let sz_h = format_bytes(g.size);
        let wasted_h = format_bytes(g.wasted_bytes);
        for (idx, &nid) in g.node_ids.iter().enumerate() {
            let role = if idx == 0 { "Original" } else { "Duplicate" };
            let rel = report.node_rel_path(nid);
            writeln!(
                w,
                "{},{},{},{},{},{},{},{},{}",
                gidx + 1,
                csv_escape(&g.hash_hex),
                g.node_ids.len(),
                g.size,
                csv_escape(&sz_h),
                g.wasted_bytes,
                csv_escape(&wasted_h),
                role,
                csv_escape(&rel)
            )
            .map_err(|e| e.to_string())?;
            rows += 1;
        }
    }
    w.flush().map_err(|e| e.to_string())?;
    Ok(rows)
}

fn write_duplicates_json(
    path: &Path,
    report: &ScanReport,
    dup: &DuplicateReport,
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut w = BufWriter::new(file);
    writeln!(
        w,
        "{{\n  \"root\": \"{}\",\n  \"total_wasted_bytes\": {},\n  \"group_count\": {},\n  \"groups\": [",
        json_escape(&report.root.display().to_string()),
        dup.total_wasted_bytes,
        dup.groups.len()
    )
    .map_err(|e| e.to_string())?;

    for (gidx, g) in dup.groups.iter().enumerate() {
        let comma_g = if gidx + 1 < dup.groups.len() { "," } else { "" };
        write!(
            w,
            "    {{\"group_id\":{},\"sha256\":\"{}\",\"size_bytes\":{},\"wasted_bytes\":{},\"paths\":[",
            gidx + 1,
            json_escape(&g.hash_hex),
            g.size,
            g.wasted_bytes
        )
        .map_err(|e| e.to_string())?;
        for (pidx, &nid) in g.node_ids.iter().enumerate() {
            let comma_p = if pidx + 1 < g.node_ids.len() { "," } else { "" };
            let rel = report.node_rel_path(nid);
            write!(w, "\"{}\"{}", json_escape(&rel), comma_p).map_err(|e| e.to_string())?;
        }
        writeln!(w, "]}}{}", comma_g).map_err(|e| e.to_string())?;
    }
    writeln!(w, "  ]\n}}").map_err(|e| e.to_string())?;
    w.flush().map_err(|e| e.to_string())?;
    Ok(dup.groups.len())
}

fn cleanup_csv_cell(value: &str) -> String {
    if value.starts_with(['=', '+', '-', '@', '\t', '\r', '\n']) {
        csv_escape(&format!("'{value}"))
    } else {
        csv_escape(value)
    }
}

fn write_cleanup_export(
    path: &Path,
    report: &ScanReport,
    cleanup: &CleanupResult,
    kind: CleanupKind,
    selected: &HashSet<u32>,
    stale: bool,
    json: bool,
) -> Result<usize, String> {
    use std::io::{BufWriter, Write};

    let rows: Vec<_> = cleanup.rows.iter().filter(|row| {
        report.nodes.get(row.id as usize).is_some_and(|node| node.parent != NO_PARENT)
    }).collect();
    let file = std::fs::File::create(path).map_err(|err| err.to_string())?;
    let mut writer = BufWriter::new(file);
    let root = report.root.display().to_string();
    let total: u64 = rows.iter().map(|row| report.nodes[row.id as usize].size).sum();
    let result = (|| -> std::io::Result<()> {
        if json {
            writeln!(writer,
                "{{\n  \"root\": \"{}\",\n  \"category\": \"{}\",\n  \"candidate_count\": {},\n  \"potential_bytes\": {},\n  \"unreadable\": {},\n  \"stale\": {},\n  \"items\": [",
                json_escape(&root), json_escape(kind.label()), rows.len(), total, cleanup.unreadable, stale)?;
        } else {
            writeln!(writer, "root,category,path,type,size_bytes,size_human,reason,selected,stale")?;
        }
        for (index, row) in rows.iter().enumerate() {
            let node = &report.nodes[row.id as usize];
            let rel = report.node_rel_path(row.id);
            let item_type = if node.is_dir { "dir" } else { "file" };
            let checked = selected.contains(&row.id);
            if json {
                let comma = if index + 1 < rows.len() { "," } else { "" };
                writeln!(writer,
                    "    {{\"path\":\"{}\",\"type\":\"{}\",\"size_bytes\":{},\"size_human\":\"{}\",\"reason\":\"{}\",\"selected\":{}}}{}",
                    json_escape(&rel), item_type, node.size, json_escape(&format_bytes(node.size)),
                    json_escape(&row.reason), checked, comma)?;
            } else {
                writeln!(writer, "{},{},{},{},{},{},{},{},{}",
                    cleanup_csv_cell(&root), csv_escape(kind.label()), cleanup_csv_cell(&rel),
                    item_type, node.size, csv_escape(&format_bytes(node.size)),
                    cleanup_csv_cell(&row.reason), checked, stale)?;
            }
        }
        if json { writeln!(writer, "  ]\n}}")?; }
        writer.flush()
    })();
    result.map_err(|err| err.to_string())?;
    Ok(rows.len())
}

impl QuotaApp {
    pub fn new(cc: &eframe::CreationContext<'_>, initial_scan: Option<PathBuf>) -> Self {
        let has_serif = Self::configure_fonts(&cc.egui_ctx);
        Self::configure_theme(&cc.egui_ctx);
        let drives = Vec::new();
        let elevated = is_elevated();
        let res_cfg = load_resource_settings();
        disk_limiter().set_limit_mbps(res_cfg.disk_limit_mbps);
        set_cpu_limit_pct(res_cfg.cpu_limit_pct);
        set_ram_limit_mb(res_cfg.ram_limit_mb);
        let default_target = initial_scan
            .as_ref()
            .map(|p| p.display().to_string())
            .or_else(|| std::env::var("SystemDrive").ok().map(|drive| format!("{drive}\\")))
            .unwrap_or_default();
        let init_log = if elevated {
            "Administrator mode active ($MFT enabled) — choose a drive or folder to scan."
                .to_string()
        } else {
            "Select a drive above or Browse Folder to scan disk space.".to_string()
        };

        let mut app = Self {
            drives,
            drive_refresh: None,
            target_path: default_target,
            report: None,
            dup_report: None,
            cleanup_kind: CleanupKind::Suggestions,
            cleanup_min_mb: 1,
            cleanup_min_days: 365,
            cleanup_result: None,
            cleanup_gen: u64::MAX,
            cleanup_cancel: None,
            cleanup_empty_selected: HashSet::new(),
            tab: ViewTab::Treemap,
            zoom_node_id: 0,
            active_node: None,
            scroll_to_node: None,
            split_ratio: load_split_ratio(),
            expanded_dirs: HashSet::from([0]),
            selected_nodes: HashSet::new(),
            permanent_delete: false,
            min_dup_mb: 1,
            search_filter: String::new(),
            ext_filter: None,
            context_menu: None,
            pending_delete: None,
            busy: false,
            busy_label: String::new(),
            counters: None,
            duplicate_progress: None,
            duplicate_exclusions: load_duplicate_exclusions(),
            duplicates_after_scan: false,
            rx: None,
            logs: vec![init_log],
            cached_tiles: Vec::new(),
            protected_tiles: HashMap::new(),
            protected_tiles_gen: 0,
            cached_report_gen: u64::MAX,
            cached_ram_cap: 0,
            cached_zoom_id: u32::MAX,
            cached_bounds: Rect::NOTHING,
            cached_cam_zoom: 1.0,
            cached_cam_pan_x: 0.0,
            cached_cam_pan_y: 0.0,
            last_cam_zoom_node: 0,
            cam_zoom: 1.0,
            cam_pan_x: 0.0,
            cam_pan_y: 0.0,
            report_gen: 0,
            search_cache_query: String::new(),
            search_cache_zoom: u32::MAX,
            search_cache_gen: 0,
            tree_rows: Vec::new(),
            tree_rows_key: None,
            search_pending: Vec::new(),
            search_rows: Vec::new(),
            large_files_key: None,
            large_files_cursor: 0,
            large_files_rows: Vec::new(),
            search_match_ids: HashSet::new(),
            search_ancestor_ids: HashSet::new(),
            show_log: true,
            has_serif,
            title_bar_initialized: false,
            elevated,
            disk_limit_mbps: res_cfg.disk_limit_mbps,
            cpu_limit_pct: res_cfg.cpu_limit_pct,
            ram_limit_mb: res_cfg.ram_limit_mb,
            fs_watcher: None,
            live_scan: res_cfg.live_scan,
        };
        app.refresh_drives(cc.egui_ctx.clone());
        if let Some(dir) = initial_scan {
            if dir.is_dir() {
                app.start_scan(dir);
            }
        }
        app
    }

    fn collect_export_treemap_ids(&mut self) -> Vec<u32> {
        self.refresh_search_cache(None);
        let Some(report) = &self.report else {
            return Vec::new();
        };
        let nodes = &report.nodes;
        if self.zoom_node_id as usize >= nodes.len() {
            return Vec::new();
        }
        let active_ext = self.ext_filter.as_deref();
        let search_active = !self.search_cache_query.is_empty() && self.search_pending.is_empty();
        let mut out = Vec::new();
        let mut stack = vec![self.zoom_node_id];
        while let Some(nid) = stack.pop() {
            let n = &nodes[nid as usize];
            if nid != 0 && n.parent == NO_PARENT {
                continue;
            }
            let ext_ok = active_ext
                .map(|ext| node_matches_ext(report, nid, ext))
                .unwrap_or(true);
            let search_ok = if search_active {
                nid == self.zoom_node_id
                    || node_matches_search(
                        report,
                        nid,
                        self.zoom_node_id,
                        &self.search_match_ids,
                        &self.search_ancestor_ids,
                    )
            } else {
                true
            };
            if ext_ok && search_ok {
                out.push(nid);
            }
            if n.is_dir {
                for &cid in report.node_children(nid).iter().rev() {
                    stack.push(cid);
                }
            }
        }
        out.sort_unstable_by(|&a, &b| nodes[b as usize].size.cmp(&nodes[a as usize].size));
        out
    }

    fn handle_export(&mut self, action: ExportAction) {
        match action {
            ExportAction::TreemapCsv => {
                let ids = self.collect_export_treemap_ids();
                let Some(report) = &self.report else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_treemap.csv")
                    .add_filter("CSV", &["csv"])
                    .save_file()
                {
                    match write_treemap_csv(&save_path, report, self.zoom_node_id, &ids) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} treemap entries to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
            ExportAction::TreemapJson => {
                let ids = self.collect_export_treemap_ids();
                let Some(report) = &self.report else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_treemap.json")
                    .add_filter("JSON", &["json"])
                    .save_file()
                {
                    match write_treemap_json(&save_path, report, self.zoom_node_id, &ids) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} treemap entries to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
            ExportAction::CleanupCsv | ExportAction::CleanupJson => {
                let (Some(report), Some(cleanup)) = (&self.report, &self.cleanup_result) else {
                    return;
                };
                let json = matches!(action, ExportAction::CleanupJson);
                let (extension, label) = if json { ("json", "JSON") } else { ("csv", "CSV") };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name(format!("quota_cleanup.{extension}"))
                    .add_filter(label, &[extension])
                    .save_file()
                {
                    match write_cleanup_export(
                        &save_path, report, cleanup, self.cleanup_kind, &self.selected_nodes,
                        self.cleanup_gen != self.report_gen, json,
                    ) {
                        Ok(n) => self.push_log(format!("Exported {n} cleanup candidates to {}", save_path.display())),
                        Err(err) => self.push_log(format!("Export error: {err}")),
                    }
                }
            }
            ExportAction::DuplicatesCsv => {
                let (Some(report), Some(dup)) = (&self.report, &self.dup_report) else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_duplicates.csv")
                    .add_filter("CSV", &["csv"])
                    .save_file()
                {
                    match write_duplicates_csv(&save_path, report, dup) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} duplicate file rows to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
            ExportAction::DuplicatesJson => {
                let (Some(report), Some(dup)) = (&self.report, &self.dup_report) else {
                    return;
                };
                if let Some(save_path) = rfd::FileDialog::new()
                    .set_file_name("quota_duplicates.json")
                    .add_filter("JSON", &["json"])
                    .save_file()
                {
                    match write_duplicates_json(&save_path, report, dup) {
                        Ok(n) => self.push_log(format!(
                            "Exported {n} duplicate groups to {}",
                            save_path.display()
                        )),
                        Err(e) => self.push_log(format!("Export error: {e}")),
                    }
                }
            }
        }
    }

    fn refresh_search_cache(&mut self, ctx: Option<&egui::Context>) {
        let needle = self.search_filter.trim().to_ascii_lowercase();
        if self.search_cache_query != needle
            || self.search_cache_zoom != self.zoom_node_id
            || self.search_cache_gen != self.report_gen
        {
            self.search_cache_query = needle.clone();
            self.search_cache_zoom = self.zoom_node_id;
            self.search_cache_gen = self.report_gen;
            self.search_rows.clear();
            self.search_match_ids.clear();
            self.search_ancestor_ids.clear();
            self.search_pending.clear();
            if !needle.is_empty() {
                self.search_pending.push(self.zoom_node_id);
            }
        }

        if self.search_pending.is_empty() {
            return;
        }
        let Some(report) = &self.report else {
            return;
        };
        let nodes = &report.nodes;
        if self.zoom_node_id as usize >= nodes.len() {
            return;
        }

        let has_sep = needle.contains('\\') || needle.contains('/');
        let norm_needle = if has_sep {
            needle.replace('/', "\\")
        } else {
            needle
        };

        let deadline = std::time::Instant::now() + std::time::Duration::from_millis(3);
        let mut visited = 0;
        while let Some(nid) = self.search_pending.pop() {
            let node = &nodes[nid as usize];
            if nid != self.zoom_node_id {
                let matched = if has_sep {
                    contains_ignore_case(&report.node_rel_path(nid), &norm_needle)
                } else {
                    contains_ignore_case(report.node_name(nid), &norm_needle)
                };
                if matched {
                    self.search_match_ids.insert(nid);
                    let mut p = node.parent;
                    let mut guard = 0usize;
                    while p != NO_PARENT && guard < 128 {
                        guard += 1;
                        if !self.search_ancestor_ids.insert(p) {
                            break;
                        }
                        if p == self.zoom_node_id {
                            break;
                        }
                        p = nodes[p as usize].parent;
                    }
                }
            }
            if node.is_dir {
                for &cid in report.node_children(nid).iter().rev() {
                    self.search_pending.push(cid);
                }
            }
            visited += 1;
            if visited % 128 == 0
                && !self.search_pending.is_empty()
                && std::time::Instant::now() >= deadline
            {
                if let Some(ctx) = ctx {
                    ctx.request_repaint();
                    return;
                }
            }
        }

        if self.search_match_ids.is_empty() {
            return;
        }

        let max_rows = effective_tree_row_cap();
        let mut row_stack = vec![(self.zoom_node_id, 0usize)];
        while let Some((nid, depth)) = row_stack.pop() {
            self.search_rows.push((nid, depth));
            if self.search_rows.len() >= max_rows {
                break;
            }
            let node = &nodes[nid as usize];
            if node.is_dir && (nid == self.zoom_node_id || self.search_ancestor_ids.contains(&nid))
            {
                for &cid in report.node_children(nid).iter().rev() {
                    if self.search_match_ids.contains(&cid)
                        || self.search_ancestor_ids.contains(&cid)
                    {
                        row_stack.push((cid, depth + 1));
                    }
                }
            }
        }
    }

    fn push_log(&mut self, msg: String) {
        let max_logs = if ram_limit_mb() < 512 { 40 } else { 120 };
        self.logs.push(msg);
        if self.logs.len() > max_logs {
            let excess = self.logs.len() - max_logs;
            self.logs.drain(0..excess);
        }
    }

    fn configure_fonts(ctx: &egui::Context) -> bool {
        let mut fonts = FontDefinitions::default();
        let mut has_serif = false;
        let windir = std::env::var("WINDIR").unwrap_or_else(|_| "C:\\Windows".to_string());
        for name in ["times.ttf", "georgia.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("editorial_serif".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Name("EditorialSerif".into()))
                    .or_default()
                    .insert(0, "editorial_serif".to_owned());
                has_serif = true;
                break;
            }
        }
        for name in ["Geist-Regular.ttf", "Inter-Regular.ttf", "Aptos.ttf", "segoeui.ttf", "arial.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("ui_sans".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Proportional)
                    .or_default()
                    .insert(0, "ui_sans".to_owned());
                break;
            }
        }
        for name in ["GeistMono-Regular.ttf", "CascadiaMono.ttf", "consola.ttf", "cour.ttf"] {
            let path = format!("{windir}\\Fonts\\{name}");
            if let Ok(bytes) = std::fs::read(&path) {
                fonts
                    .font_data
                    .insert("ui_mono".to_owned(), FontData::from_owned(bytes));
                fonts
                    .families
                    .entry(FontFamily::Monospace)
                    .or_default()
                    .insert(0, "ui_mono".to_owned());
                break;
            }
        }
        ctx.set_fonts(fonts);
        has_serif
    }

    fn configure_theme(ctx: &egui::Context) {
        let mut style = (*ctx.style()).clone();
        let mut visuals = egui::Visuals::dark();
        let black = Color32::BLACK;
        let thumb = Color32::from_rgb(38, 38, 38);
        let thumb_hover = Color32::from_rgb(64, 64, 64);

        visuals.dark_mode = true;
        visuals.panel_fill = black;
        visuals.window_fill = black;
        visuals.extreme_bg_color = black;
        visuals.faint_bg_color = Color32::from_rgb(10, 10, 10);
        visuals.selection.bg_fill = Color32::from_rgb(38, 38, 38);
        visuals.selection.stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.text_cursor.stroke = Stroke::new(1.5_f32, Color32::WHITE);
        visuals.popup_shadow = egui::epaint::Shadow::NONE;
        visuals.window_shadow = egui::epaint::Shadow::NONE;
        visuals.window_rounding = Rounding::ZERO;
        visuals.menu_rounding = Rounding::ZERO;
        visuals.window_stroke = Stroke::new(1.0_f32, Color32::from_rgb(64, 64, 64));
        visuals.widgets.noninteractive.bg_fill = black;
        visuals.widgets.noninteractive.weak_bg_fill = black;
        visuals.widgets.noninteractive.bg_stroke =
            Stroke::new(1.0_f32, Color32::from_rgb(28, 28, 28));
        visuals.widgets.noninteractive.fg_stroke =
            Stroke::new(1.0_f32, Color32::from_rgb(163, 163, 163));
        visuals.widgets.noninteractive.rounding = Rounding::ZERO;
        visuals.widgets.inactive.bg_fill = thumb;
        visuals.widgets.inactive.weak_bg_fill = thumb;
        visuals.widgets.inactive.bg_stroke =
            Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38));
        visuals.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, Color32::from_rgb(212, 212, 212));
        visuals.widgets.inactive.rounding = Rounding::ZERO;
        visuals.widgets.hovered.bg_fill = thumb_hover;
        visuals.widgets.hovered.weak_bg_fill = thumb_hover;
        visuals.widgets.hovered.bg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.hovered.rounding = Rounding::ZERO;
        visuals.widgets.active.bg_fill = thumb_hover;
        visuals.widgets.active.weak_bg_fill = thumb_hover;
        visuals.widgets.active.bg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.active.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.active.rounding = Rounding::ZERO;
        visuals.widgets.open.bg_fill = black;
        visuals.widgets.open.weak_bg_fill = black;
        visuals.widgets.open.bg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.open.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
        visuals.widgets.open.rounding = Rounding::ZERO;
        style.visuals = visuals;
        style.spacing.item_spacing = Vec2::new(8.0_f32, 0.0_f32);
        style.spacing.scroll = egui::style::ScrollStyle {
            floating: false,
            bar_width: 6.0_f32,
            handle_min_length: 24.0_f32,
            bar_inner_margin: 0.0_f32,
            bar_outer_margin: 0.0_f32,
            foreground_color: false,
            ..Default::default()
        };
        ctx.set_style(style);
    }

    fn update_fs_watcher(&mut self, ctx: &egui::Context) {
        if !self.live_scan {
            self.fs_watcher = None;
        } else if self.fs_watcher.is_none() && self.counters.is_none() {
            if let Some(report) = &self.report {
                self.fs_watcher = FsWatcher::start(report.root.clone(), ctx.clone());
            }
        }
    }

    fn refresh_drives(&mut self, ctx: egui::Context) {
        let (tx, rx) = mpsc::channel();
        self.drive_refresh = Some(rx);
        thread::spawn(move || {
            let _ = tx.send(list_drives());
            ctx.request_repaint();
        });
    }

    fn start_scan(&mut self, path: PathBuf) {
        if self.busy {
            return;
        }
        if let Some(watcher) = self.fs_watcher.take() {
            thread::spawn(move || drop(watcher));
        }
        self.target_path = path.display().to_string();
        self.busy = true;
        self.busy_label = format!("Scanning {}...", self.target_path);
        if let Some(old_dup) = self.dup_report.take() {
            thread::spawn(move || drop(old_dup));
        }
        self.selected_nodes.clear();
        self.cleanup_empty_selected.clear();
        self.cleanup_result = None;
        self.active_node = None;
        self.scroll_to_node = None;
        self.ext_filter = None;
        self.context_menu = None;
        self.pending_delete = None;
        self.cached_tiles.clear();
        self.cached_zoom_id = u32::MAX;
        self.cam_zoom = 1.0;
        self.cam_pan_x = 0.0;
        self.cam_pan_y = 0.0;
        self.push_log(format!("Scanning {}", self.target_path));

        let counters = Arc::new(ScanCounters::new());
        self.counters = Some(Arc::clone(&counters));
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);

        thread::spawn(move || {
            let report = scan_path(&path, &counters);
            let _ = tx.send(WorkerMsg::Scanned(report));
        });
    }

    fn start_cleanup(&mut self, ctx: &egui::Context) {
        if self.busy { return; }
        let Some(report) = self.report.clone() else { return; };
        let kind = self.cleanup_kind;
        let min_bytes = u64::from(self.cleanup_min_mb) * 1024 * 1024;
        let min_days = self.cleanup_min_days;
        let cancel = Arc::new(AtomicBool::new(false));
        self.cleanup_cancel = Some(Arc::clone(&cancel));
        self.cleanup_result = None;
        self.cleanup_gen = self.report_gen;
        self.busy = true;
        self.busy_label = format!("Finding {}...", kind.label().to_lowercase());
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);
        let ctx = ctx.clone();
        thread::spawn(move || {
            let result = find_cleanup_candidates(&report, kind, min_bytes, min_days, &cancel);
            let _ = tx.send(WorkerMsg::Cleanup(result));
            ctx.request_repaint();
        });
    }

    fn start_duplicates(&mut self) {
        if self.busy {
            return;
        }
        let Some(report) = self.report.clone() else {
            let target = PathBuf::from(&self.target_path);
            if target.is_dir() {
                self.start_scan(target);
                self.duplicates_after_scan = true;
            } else {
                self.push_log("No default drive is available for duplicate checking.".to_string());
            }
            return;
        };
        self.busy = true;
        self.busy_label = "Checking for duplicates...".to_string();
        self.push_log(format!("Searching duplicates (>= {} MB)...", self.min_dup_mb));
        let min_bytes = self.min_dup_mb.saturating_mul(1024 * 1024);
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);
        let progress = Arc::new(DuplicateProgress::default());
        self.duplicate_progress = Some(Arc::clone(&progress));
        let exclusions = self.duplicate_exclusions.clone();

        thread::spawn(move || {
            let result = find_duplicates_cancellable(&report, min_bytes, &exclusions, &progress);
            // Release the shared report before the UI resumes applying live changes.
            drop(report);
            let _ = tx.send(WorkerMsg::Duplicates(result));
        });
    }

    fn draw_duplicate_exclusions(&mut self, ui: &mut egui::Ui) {
        let label = if self.duplicate_exclusions.is_empty() {
            "Exclude Folders".to_string()
        } else {
            format!("Excluded ({})", self.duplicate_exclusions.len())
        };
        let button = Self::ui_button(
            ui,
            &label,
            if self.duplicate_exclusions.is_empty() {
                BtnStyle::Outline
            } else {
                BtnStyle::ActiveOutline
            },
            !self.busy,
            32.0,
        )
            .on_hover_text("Skip these folders and their contents in future duplicate checks");
        let id = ui.make_persistent_id("duplicate_exclusions");
        if button.clicked() {
            ui.memory_mut(|memory| memory.toggle_popup(id));
        }
        let mut changed = false;
        egui::popup_below_widget(
            ui,
            id,
            &button,
            egui::PopupCloseBehavior::CloseOnClickOutside,
            |ui| {
                ui.set_width(300.0);
                ui.spacing_mut().item_spacing = Vec2::new(8.0_f32, 6.0_f32);
                if Self::ui_button(ui, "Add Folder…", BtnStyle::OutlineInvert, true, 30.0).clicked() {
                    if let Some(path) = rfd::FileDialog::new().pick_folder() {
                        if !self.duplicate_exclusions.contains(&path) {
                            self.duplicate_exclusions.push(path);
                            changed = true;
                        }
                    }
                }
                let mut remove = None;
                egui::ScrollArea::vertical()
                    .max_height(180.0)
                    .show(ui, |ui| {
                        for (index, path) in self.duplicate_exclusions.iter().enumerate() {
                            ui.push_id(index, |ui| {
                                ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                                    if Self::ui_button(ui, "Remove", BtnStyle::Ghost, true, 22.0).clicked() {
                                        remove = Some(index);
                                    }
                                    ui.with_layout(
                                        egui::Layout::left_to_right(Align::Center),
                                        |ui| {
                                            ui.add(
                                                egui::Label::new(path.display().to_string())
                                                    .truncate(),
                                            );
                                        },
                                    );
                                })
                            });
                        }
                    });
                if let Some(index) = remove {
                    self.duplicate_exclusions.remove(index);
                    changed = true;
                }
            },
        );
        if changed {
            let path = duplicate_exclusions_path();
            let body = self
                .duplicate_exclusions
                .iter()
                .map(|path| path.display().to_string())
                .collect::<Vec<_>>()
                .join("\n");
            let result = std::fs::create_dir_all(path.parent().unwrap_or(Path::new(".")))
                .and_then(|_| std::fs::write(path, body));
            if let Err(err) = result {
                self.push_log(format!("Could not save duplicate exclusions: {err}"));
            }
        }
    }

    fn prepare_delete_selected(&mut self) {
        let Some(report) = &self.report else {
            return;
        };
        if self.busy || self.selected_nodes.is_empty() {
            return;
        }
        let mut items = Vec::new();
        let mut total_bytes = 0u64;
        let mut protected_warnings = Vec::new();
        for &id in &self.selected_nodes {
            if let Some(node) = report.nodes.get(id as usize) {
                if node.parent != NO_PARENT {
                    let mut ancestor = node.parent;
                    let mut covered = false;
                    while ancestor != NO_PARENT {
                        if self.selected_nodes.contains(&ancestor) { covered = true; break; }
                        ancestor = report.nodes[ancestor as usize].parent;
                    }
                    if covered { continue; }
                    let full_path = report.node_path(id);
                    if let Some(reason) = is_protected_system_path(&full_path) {
                        protected_warnings.push((full_path.display().to_string(), reason));
                    }
                    total_bytes += node.size;
                    items.push((full_path, node.size, node.is_dir));
                }
            }
        }
        if items.is_empty() {
            return;
        }
        self.pending_delete = Some(PendingDelete {
            items,
            total_bytes,
            protected_warnings,
        });
    }

    fn execute_delete(&mut self, items: Vec<(PathBuf, u64, bool)>) {
        if self.busy || items.is_empty() {
            return;
        }
        let permanent = self.permanent_delete;
        self.busy = true;
        self.busy_label = format!("Deleting {} items...", items.len());
        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);

        let empty_only = self.cleanup_empty_selected.clone();
        thread::spawn(move || {
            let res = delete_targets(&items, permanent, &empty_only);
            let _ = tx.send(WorkerMsg::Deleted(res));
        });
    }

    fn poll_worker(&mut self, ctx: &egui::Context) {
        let mut finished: Option<WorkerMsg> = None;

        if let Some(rx) = &self.rx {
            if let Ok(msg) = rx.try_recv() {
                finished = Some(msg);
            }
        }

        match finished {
            Some(WorkerMsg::Scanned(report)) => {
                let check_duplicates = std::mem::take(&mut self.duplicates_after_scan)
                    && !report.cancelled
                    && !report.nodes.is_empty();
                if report.cancelled {
                    self.push_log("Scan cancelled by user.".to_string());
                } else {
                    self.push_log(format!(
                        "Scanned {} files across {} dirs ({}) in {} ms [{}] (skipped {})",
                        report.total_files,
                        report.total_dirs,
                        format_bytes(report.total_bytes),
                        report.duration_ms,
                        report.scan_engine,
                        report.skipped_entries
                    ));
                    if let Some(counters) = &self.counters {
                        let tree_ms = counters.tree_ready_ms.load(Ordering::Relaxed);
                        self.push_log(format!(
                            "Scan and tree: {tree_ms} ms | File and extension indexes: {} ms",
                            report.duration_ms.saturating_sub(tree_ms),
                        ));
                    }
                    if report.scan_engine == "NTFS $MFT" {
                        if let Some(counters) = &self.counters {
                            let parse_ms = counters.directory_walk_ms.load(Ordering::Relaxed);
                            let tree = counters.tree_ready_ms.load(Ordering::Relaxed);
                            self.push_log(format!(
                                "MFT read & parse: {parse_ms} ms | Tree build: {} ms",
                                tree.saturating_sub(parse_ms)
                            ));
                        }
                    } else {
                        if let Some(counters) = &self.counters {
                            let walk = counters.directory_walk_ms.load(Ordering::Relaxed);
                            let tree = counters.tree_ready_ms.load(Ordering::Relaxed);
                            self.push_log(format!(
                                "Directory walk: {walk} ms | Arena build: {} ms",
                                tree.saturating_sub(walk)
                            ));
                        }
                        if report.root.to_string_lossy().len() <= 3 {
                            self.push_log(
                                "Tip: Click \"Admin (MFT)\" above to relaunch as Administrator for faster NTFS $MFT drive scans."
                                    .to_string(),
                            );
                        }
                    }
                    if let Some(old_report) = self.report.replace(Arc::new(report)) {
                        thread::spawn(move || drop(old_report));
                    }
                    self.zoom_node_id = 0;
                    self.last_cam_zoom_node = 0;
                    self.cam_zoom = 1.0;
                    self.cam_pan_x = 0.0;
                    self.cam_pan_y = 0.0;
                    self.report_gen = self.report_gen.wrapping_add(1);
                    self.active_node = None;
                    self.scroll_to_node = None;
                    self.expanded_dirs = HashSet::from([0]);
                    self.cached_tiles.clear();
                    self.cached_zoom_id = u32::MAX;
                }
                self.busy = false;
                self.busy_label.clear();
                self.counters = None;
                self.update_fs_watcher(ctx);
                self.rx = None;
                if check_duplicates {
                    self.start_duplicates();
                }
            }
            Some(WorkerMsg::Duplicates(result)) => {
                let cancelled = self
                    .duplicate_progress
                    .take()
                    .is_some_and(|flag| flag.cancelled.load(Ordering::Relaxed));
                if let Some(dup) = result.filter(|_| !cancelled) {
                    self.push_log(format!(
                        "Found {} duplicate groups ({} reclaimable, hashed {} candidates) in {} ms",
                        dup.groups.len(),
                        format_bytes(dup.total_wasted_bytes),
                        dup.hashed_candidates,
                        dup.duration_ms
                    ));
                    self.dup_report = Some(dup);
                } else {
                    self.push_log("Duplicate check cancelled.".to_string());
                }
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
            }
            Some(WorkerMsg::Cleanup(result)) => {
                let cancelled = self.cleanup_cancel.take().is_some_and(|flag| flag.load(Ordering::Relaxed));
                self.cleanup_result = if cancelled { None } else { result };
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
            }
            Some(WorkerMsg::Deleted(res)) => {
                self.push_log(format!(
                    "Deleted {} items ({} freed, mode: {})",
                    res.deleted_count,
                    format_bytes(res.freed_bytes),
                    if self.permanent_delete {
                        "Permanent"
                    } else {
                        "Recycle Bin"
                    }
                ));
                for err in res.errors {
                    self.push_log(format!("Error: {err}"));
                }
                if let Some(report) = &mut self.report {
                    if Arc::make_mut(report).remove_paths(&res.deleted_paths) {
                        self.report_gen = self.report_gen.wrapping_add(1);
                        if self.zoom_node_id != 0
                            && report
                                .nodes
                                .get(self.zoom_node_id as usize)
                                .is_some_and(|n| n.parent == NO_PARENT)
                        {
                            self.zoom_node_id = 0;
                        }
                        self.cached_tiles.clear();
                        self.cached_zoom_id = u32::MAX;
                    }
                }
                if let Some(old_dup) = self.dup_report.take() {
                    thread::spawn(move || drop(old_dup));
                }
                self.selected_nodes.clear();
                self.cleanup_empty_selected.clear();
                self.cleanup_result = None;
                self.active_node = None;
                self.refresh_drives(ctx.clone());
                self.busy = false;
                self.busy_label.clear();
                self.rx = None;
                trim_working_set();
            }
            None => {}
        }

        if !self.busy {
            let mut changed_any = false;
            if let (Some(w), Some(report)) = (&self.fs_watcher, &mut self.report) {
                while let Ok(batch) = w.rx.try_recv() {
                    if Arc::make_mut(report).apply_fs_changes(&batch) {
                        changed_any = true;
                    }
                }
            }
            if changed_any {
                if let (Some(result), Some(report)) = (&mut self.cleanup_result, &self.report) {
                    result.rows.retain(|row| report.nodes.get(row.id as usize).is_some_and(|node| node.parent != NO_PARENT));
                    result.bytes = result.rows.iter().map(|row| report.nodes[row.id as usize].size).sum();
                }
                self.report_gen = self.report_gen.wrapping_add(1);
                self.cached_zoom_id = u32::MAX;
                if let Some(report) = &self.report {
                    if self.zoom_node_id != 0
                        && report
                            .nodes
                            .get(self.zoom_node_id as usize)
                            .is_some_and(|n| n.parent == NO_PARENT)
                    {
                        self.zoom_node_id = 0;
                    }
                    if let Some(aid) = self.active_node {
                        if aid != 0
                            && report
                                .nodes
                                .get(aid as usize)
                                .is_some_and(|n| n.parent == NO_PARENT)
                        {
                            self.active_node = None;
                        }
                    }
                }
            }
        }
    }

    fn selected_bytes(&self) -> u64 {
        let Some(report) = &self.report else {
            return 0;
        };
        self.selected_nodes
            .iter()
            .filter_map(|&id| report.nodes.get(id as usize))
            .map(|n| n.size)
            .sum()
    }

    fn reveal_in_tree(&mut self, node_id: u32) {
        let Some(report) = &self.report else {
            return;
        };
        let mut cur = report
            .nodes
            .get(node_id as usize)
            .map(|n| n.parent)
            .unwrap_or(NO_PARENT);
        while cur != NO_PARENT {
            self.expanded_dirs.insert(cur);
            if cur == self.zoom_node_id {
                break;
            }
            cur = report
                .nodes
                .get(cur as usize)
                .map(|n| n.parent)
                .unwrap_or(NO_PARENT);
        }
        self.expanded_dirs.insert(self.zoom_node_id);
        self.active_node = Some(node_id);
        self.scroll_to_node = Some(node_id);
        self.tree_rows_key = None;
    }

    fn open_node_context_menu(&mut self, ctx: &egui::Context, pos: Pos2, node_id: u32) {
        self.active_node = Some(node_id);
        self.context_menu = Some(ContextMenuState {
            kind: ContextMenuKind::Node(node_id),
            pos,
            active_index: None,
            just_opened: true,
            screen_size: ctx.screen_rect().size(),
            last_rect: None,
        });
    }

    fn open_workspace_context_menu(&mut self, ctx: &egui::Context, pos: Pos2) {
        self.context_menu = Some(ContextMenuState {
            kind: ContextMenuKind::Workspace,
            pos,
            active_index: None,
            just_opened: true,
            screen_size: ctx.screen_rect().size(),
            last_rect: None,
        });
    }

    fn build_context_menu_items(&self, kind: ContextMenuKind) -> Vec<ContextMenuItem> {
        let mut items = Vec::new();
        match kind {
            ContextMenuKind::Node(nid) => {
                let Some(report) = self.report.as_ref() else {
                    return items;
                };
                let Some(node) = report.nodes.get(nid as usize) else {
                    return items;
                };
                let full = report.node_path(nid);
                items.push(ContextMenuItem::Action {
                    label: "Open in Explorer".to_owned(),
                    hint: None,
                    checked: false,
                    disabled: false,
                    action: ContextMenuAction::OpenInExplorer(full.clone()),
                });
                items.push(ContextMenuItem::Action {
                    label: "Copy Full Path".to_owned(),
                    hint: Some("Ctrl+C"),
                    checked: false,
                    disabled: false,
                    action: ContextMenuAction::CopyFullPath(full),
                });
                items.push(ContextMenuItem::Separator);
                if node.is_dir {
                    items.push(ContextMenuItem::Action {
                        label: "Zoom Into Folder".to_owned(),
                        hint: None,
                        checked: false,
                        disabled: false,
                        action: ContextMenuAction::ZoomIntoFolder(nid),
                    });
                } else {
                    items.push(ContextMenuItem::Action {
                        label: "Zoom To Parent Folder".to_owned(),
                        hint: None,
                        checked: false,
                        disabled: node.parent == NO_PARENT,
                        action: ContextMenuAction::ZoomToParent(node.parent),
                    });
                    let ext = report.node_ext(nid);
                    if !ext.is_empty() {
                        let ext_l = ext.to_ascii_lowercase();
                        let checked = self.ext_filter.as_deref() == Some(ext_l.as_str());
                        items.push(ContextMenuItem::Action {
                            label: format!("Highlight .{ext_l} Files"),
                            hint: None,
                            checked,
                            disabled: false,
                            action: ContextMenuAction::HighlightExt(ext_l),
                        });
                    }
                }
                if self.ext_filter.is_some() {
                    items.push(ContextMenuItem::Action {
                        label: "Clear Extension Highlight".to_owned(),
                        hint: None,
                        checked: true,
                        disabled: false,
                        action: ContextMenuAction::ClearExtFilter,
                    });
                }
                if node.parent != NO_PARENT {
                    let is_selected = self.selected_nodes.contains(&nid);
                    items.push(ContextMenuItem::Separator);
                    items.push(ContextMenuItem::Action {
                        label: if is_selected {
                            "Deselect Item".to_owned()
                        } else {
                            "Select Item".to_owned()
                        },
                        hint: None,
                        checked: is_selected,
                        disabled: false,
                        action: ContextMenuAction::ToggleSelect(nid),
                    });
                }
            }
            ContextMenuKind::Workspace => {
                let can_rescan = !self.busy
                    && !self.target_path.is_empty()
                    && Path::new(&self.target_path).is_dir();
                items.push(ContextMenuItem::Action {
                    label: "Rescan".to_owned(),
                    hint: None,
                    checked: false,
                    disabled: !can_rescan,
                    action: ContextMenuAction::Rescan,
                });
                items.push(ContextMenuItem::Action {
                    label: "Browse Folder...".to_owned(),
                    hint: None,
                    checked: false,
                    disabled: self.busy,
                    action: ContextMenuAction::BrowseFolder,
                });
                items.push(ContextMenuItem::Separator);
                items.push(ContextMenuItem::Action {
                    label: "Show Summary Log".to_owned(),
                    hint: None,
                    checked: self.show_log,
                    disabled: false,
                    action: ContextMenuAction::ToggleShowLog,
                });
                items.push(ContextMenuItem::Action {
                    label: "Live Scanning".to_owned(),
                    hint: None,
                    checked: self.live_scan,
                    disabled: false,
                    action: ContextMenuAction::ToggleLiveScan,
                });
                if self.ext_filter.is_some() {
                    items.push(ContextMenuItem::Action {
                        label: "Clear Extension Highlight".to_owned(),
                        hint: None,
                        checked: true,
                        disabled: false,
                        action: ContextMenuAction::ClearExtFilter,
                    });
                }
            }
        }
        items
    }

    fn render_context_menu(&mut self, ctx: &egui::Context) {
        let Some((kind, anchor_pos, mut active_index, just_opened, prev_screen_size)) = self
            .context_menu
            .as_ref()
            .map(|s| (s.kind, s.pos, s.active_index, s.just_opened, s.screen_size))
        else {
            return;
        };

        let items = self.build_context_menu_items(kind);
        if items.is_empty() {
            self.context_menu = None;
            return;
        }

        let screen_rect = ctx.screen_rect();
        let label_font = egui::FontId::proportional(12.0_f32);
        let hint_font = egui::FontId::monospace(10.0_f32);
        let pad_x = 12.0_f32;
        let pad_y = 6.0_f32;
        let gutter_w = 12.0_f32;
        let label_gap = 8.0_f32;
        let hint_gap = 16.0_f32;
        let sep_h = 9.0_f32;
        let frame_pad_y = 4.0_f32;
        let min_w = 220.0_f32;
        let max_w = 280.0_f32;

        let line_h = ctx.fonts(|f| f.row_height(&label_font)).max(15.0_f32);
        let row_h = (line_h + pad_y * 2.0_f32).max(28.0_f32);

        let mut desired_w = min_w;
        let mut total_h = frame_pad_y * 2.0_f32;
        let mut enabled_indices = Vec::new();
        for (idx, item) in items.iter().enumerate() {
            match item {
                ContextMenuItem::Separator => total_h += sep_h,
                ContextMenuItem::Action {
                    label,
                    hint,
                    disabled,
                    ..
                } => {
                    total_h += row_h;
                    if !*disabled {
                        enabled_indices.push(idx);
                    }
                    let lw = ctx.fonts(|f| {
                        f.layout_no_wrap(label.clone(), label_font.clone(), Color32::WHITE)
                            .size()
                            .x
                    });
                    let hw = hint
                        .map(|h| {
                            hint_gap
                                + ctx.fonts(|f| {
                                    f.layout_no_wrap(h.to_owned(), hint_font.clone(), Color32::WHITE)
                                        .size()
                                        .x
                                })
                        })
                        .unwrap_or(0.0_f32);
                    let item_w = pad_x * 2.0_f32 + gutter_w + label_gap + lw + hw;
                    desired_w = desired_w.max(item_w);
                }
            }
        }
        let menu_w = desired_w.clamp(min_w, max_w);
        let clamped_pos = clamp_menu_position(anchor_pos.x, anchor_pos.y, menu_w, total_h, screen_rect);

        let mut close = false;
        let mut triggered: Option<ContextMenuAction> = None;

        let (esc_pressed, down_pressed, up_pressed, home_pressed, end_pressed, confirm_pressed, scrolled, lost_focus, pointer_moved) =
            ctx.input(|i| {
                (
                    i.key_pressed(egui::Key::Escape),
                    i.key_pressed(egui::Key::ArrowDown),
                    i.key_pressed(egui::Key::ArrowUp),
                    i.key_pressed(egui::Key::Home),
                    i.key_pressed(egui::Key::End),
                    i.key_pressed(egui::Key::Enter) || i.key_pressed(egui::Key::Space),
                    i.raw_scroll_delta != Vec2::ZERO,
                    i.events
                        .iter()
                        .any(|e| matches!(e, egui::Event::WindowFocused(false))),
                    i.pointer.delta() != Vec2::ZERO,
                )
            });

        if esc_pressed || scrolled || lost_focus || screen_rect.size() != prev_screen_size {
            close = true;
        } else if !enabled_indices.is_empty() {
            if down_pressed {
                let next_pos = match active_index.and_then(|ai| enabled_indices.iter().position(|&e| e == ai)) {
                    Some(p) => (p + 1) % enabled_indices.len(),
                    None => 0,
                };
                active_index = Some(enabled_indices[next_pos]);
            } else if up_pressed {
                let next_pos = match active_index.and_then(|ai| enabled_indices.iter().position(|&e| e == ai)) {
                    Some(p) => (p + enabled_indices.len() - 1) % enabled_indices.len(),
                    None => enabled_indices.len() - 1,
                };
                active_index = Some(enabled_indices[next_pos]);
            } else if home_pressed {
                active_index = Some(enabled_indices[0]);
            } else if end_pressed {
                active_index = Some(*enabled_indices.last().unwrap());
            } else if confirm_pressed {
                if let Some(ai) = active_index {
                    if let Some(ContextMenuItem::Action {
                        disabled: false,
                        action,
                        ..
                    }) = items.get(ai)
                    {
                        triggered = Some(action.clone());
                        close = true;
                    }
                }
            }
        }

        let area_resp = egui::Area::new(egui::Id::new("quota_context_menu"))
            .order(egui::Order::Foreground)
            .fixed_pos(clamped_pos)
            .show(ctx, |ui| {
                egui::Frame::none()
                    .fill(Color32::BLACK)
                    .stroke(Stroke::new(1.0_f32, Color32::from_rgb(64, 64, 64)))
                    .shadow(egui::epaint::Shadow {
                        offset: Vec2::new(0.0_f32, 12.0_f32),
                        blur: 32.0_f32,
                        spread: 0.0_f32,
                        color: Color32::from_rgba_unmultiplied(0, 0, 0, 217),
                    })
                    .inner_margin(egui::Margin::symmetric(0.0_f32, frame_pad_y))
                    .show(ui, |ui| {
                        ui.spacing_mut().item_spacing = Vec2::ZERO;
                        ui.set_min_width(menu_w);
                        ui.set_max_width(menu_w);

                        for (idx, item) in items.iter().enumerate() {
                            match item {
                                ContextMenuItem::Separator => {
                                    let (sep_rect, _) = ui.allocate_exact_size(
                                        Vec2::new(menu_w, sep_h),
                                        Sense::hover(),
                                    );
                                    let y = sep_rect.center().y.round();
                                    ui.painter().line_segment(
                                        [Pos2::new(sep_rect.left(), y), Pos2::new(sep_rect.right(), y)],
                                        Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38)),
                                    );
                                }
                                ContextMenuItem::Action {
                                    label,
                                    hint,
                                    checked,
                                    disabled,
                                    action,
                                } => {
                                    let (row_rect, row_resp) = ui.allocate_exact_size(
                                        Vec2::new(menu_w, row_h),
                                        if *disabled {
                                            Sense::hover()
                                        } else {
                                            Sense::click()
                                        },
                                    );
                                    if row_resp.hovered() {
                                        ctx.set_cursor_icon(if *disabled {
                                            CursorIcon::NotAllowed
                                        } else {
                                            CursorIcon::PointingHand
                                        });
                                        if pointer_moved {
                                            active_index = if *disabled { None } else { Some(idx) };
                                        }
                                    }
                                    let is_active = !*disabled && active_index == Some(idx);
                                    let bg = if is_active {
                                        Color32::WHITE
                                    } else {
                                        Color32::BLACK
                                    };
                                    let label_color = if *disabled {
                                        Color32::from_rgb(82, 82, 82)
                                    } else if is_active {
                                        Color32::BLACK
                                    } else {
                                        Color32::from_rgb(229, 229, 229)
                                    };
                                    let hint_color = if *disabled || is_active {
                                        Color32::from_rgb(64, 64, 64)
                                    } else {
                                        Color32::from_rgb(115, 115, 115)
                                    };

                                    ui.painter().rect_filled(row_rect, Rounding::ZERO, bg);

                                    if *checked {
                                        let cx = row_rect.left() + pad_x + gutter_w * 0.5_f32;
                                        let cy = row_rect.center().y;
                                        let chk = Stroke::new(1.75_f32, label_color);
                                        ui.painter().line_segment(
                                            [
                                                Pos2::new(cx - 4.0_f32, cy + 0.2_f32),
                                                Pos2::new(cx - 1.2_f32, cy + 3.0_f32),
                                            ],
                                            chk,
                                        );
                                        ui.painter().line_segment(
                                            [
                                                Pos2::new(cx - 1.2_f32, cy + 3.0_f32),
                                                Pos2::new(cx + 4.2_f32, cy - 2.8_f32),
                                            ],
                                            chk,
                                        );
                                    }

                                    let hint_galley = hint.map(|h| {
                                        ctx.fonts(|f| {
                                            f.layout_no_wrap(
                                                h.to_owned(),
                                                hint_font.clone(),
                                                hint_color,
                                            )
                                        })
                                    });
                                    let reserved_hint = hint_galley
                                        .as_ref()
                                        .map(|g| g.size().x + hint_gap)
                                        .unwrap_or(0.0_f32);
                                    let label_left = row_rect.left() + pad_x + gutter_w + label_gap;
                                    let max_label_w = (row_rect.right() - pad_x - reserved_hint - label_left).max(0.0_f32);
                                    let fitted = truncate_menu_label(ctx, label, &label_font, max_label_w);
                                    let label_galley = ctx.fonts(|f| {
                                        f.layout_no_wrap(fitted, label_font.clone(), label_color)
                                    });
                                    let label_pos = Pos2::new(
                                        label_left,
                                        row_rect.center().y - label_galley.size().y * 0.5_f32,
                                    );
                                    ui.painter().galley(label_pos, label_galley, label_color);

                                    if let Some(hg) = hint_galley {
                                        let h_pos = Pos2::new(
                                            row_rect.right() - pad_x - hg.size().x,
                                            row_rect.center().y - hg.size().y * 0.5_f32,
                                        );
                                        ui.painter().galley(h_pos, hg, hint_color);
                                    }

                                    if !*disabled && row_resp.clicked() {
                                        triggered = Some(action.clone());
                                        close = true;
                                    }
                                }
                            }
                        }
                    });
            });

        if !close && !just_opened {
            let clicked_outside = ctx.input(|i| {
                i.pointer.any_pressed()
                    && i.pointer
                        .interact_pos()
                        .map(|pos| !area_resp.response.rect.contains(pos))
                        .unwrap_or(false)
            });
            if clicked_outside {
                close = true;
            }
        }

        if close {
            self.context_menu = None;
        } else if let Some(state) = &mut self.context_menu {
            state.active_index = active_index;
            state.just_opened = false;
            state.last_rect = Some(area_resp.response.rect);
        }

        if let Some(action) = triggered {
            self.execute_context_menu_action(ctx, action);
        }
    }

    fn execute_context_menu_action(&mut self, ctx: &egui::Context, action: ContextMenuAction) {
        match action {
            ContextMenuAction::OpenInExplorer(full) => {
                self.push_log(explorer_log(&full));
            }
            ContextMenuAction::CopyFullPath(full) => {
                let text = full.display().to_string();
                ctx.copy_text(text.clone());
                self.push_log(format!("Copied path: {text}"));
            }
            ContextMenuAction::ZoomIntoFolder(nid) => {
                self.zoom_node_id = nid;
                self.expanded_dirs.insert(nid);
                self.tree_rows_key = None;
                self.active_node = Some(nid);
                self.tab = ViewTab::Treemap;
            }
            ContextMenuAction::ZoomToParent(parent) => {
                if parent != NO_PARENT {
                    self.zoom_node_id = parent;
                    self.expanded_dirs.insert(parent);
                    self.tree_rows_key = None;
                    self.tab = ViewTab::Treemap;
                }
            }
            ContextMenuAction::HighlightExt(ext_l) => {
                self.ext_filter = Some(ext_l);
                self.tab = ViewTab::Treemap;
            }
            ContextMenuAction::ClearExtFilter => {
                self.ext_filter = None;
            }
            ContextMenuAction::ToggleSelect(nid) => {
                if self.selected_nodes.contains(&nid) {
                    self.selected_nodes.remove(&nid);
                    if let Some(report) = &self.report {
                        self.cleanup_empty_selected.remove(&report.node_path(nid));
                    }
                } else {
                    self.selected_nodes.insert(nid);
                    if self.tab == ViewTab::Cleanup && self.cleanup_kind == CleanupKind::EmptyFolders
                    {
                        if let Some(report) = &self.report {
                            self.cleanup_empty_selected.insert(report.node_path(nid));
                        }
                    }
                }
                self.active_node = Some(nid);
            }
            ContextMenuAction::Rescan => {
                if !self.busy && !self.target_path.is_empty() {
                    let p = PathBuf::from(&self.target_path);
                    if p.is_dir() {
                        self.start_scan(p);
                    }
                }
            }
            ContextMenuAction::BrowseFolder => {
                if !self.busy {
                    if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                        self.start_scan(folder);
                    }
                }
            }
            ContextMenuAction::ToggleShowLog => {
                self.show_log = !self.show_log;
            }
            ContextMenuAction::ToggleLiveScan => {
                self.live_scan = !self.live_scan;
                self.update_fs_watcher(ctx);
                self.push_log(if self.live_scan {
                    "Live scanning enabled".to_owned()
                } else {
                    "Live scanning disabled".to_owned()
                });
            }
        }
    }

    fn draw_hline(ui: &mut egui::Ui, color: Color32) {
        let width = ui.available_width();
        let (rect, _) = ui.allocate_exact_size(Vec2::new(width, 1.0_f32), Sense::hover());
        if ui.is_rect_visible(rect) {
            ui.painter().line_segment(
                [
                    Pos2::new(rect.left(), rect.center().y),
                    Pos2::new(rect.right(), rect.center().y),
                ],
                Stroke::new(1.0_f32, color),
            );
        }
    }

    fn ui_button(
        ui: &mut egui::Ui,
        label: &str,
        style: BtnStyle,
        enabled: bool,
        height: f32,
    ) -> egui::Response {
        let font_id = egui::FontId::proportional(12.0_f32);
        let measure =
            ui.fonts(|f| f.layout_no_wrap(label.to_owned(), font_id.clone(), Color32::WHITE));
        let pad_x = match style {
            BtnStyle::Ghost => 8.0_f32,
            BtnStyle::Primary => 18.0_f32,
            _ => 12.0_f32,
        };
        let size = Vec2::new(measure.size().x + pad_x * 2.0_f32, height);
        let (rect, response) = ui.allocate_exact_size(
            size,
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            let (fill, stroke, text_color) = match style {
                BtnStyle::Primary => {
                    if !enabled {
                        (
                            Color32::from_rgb(20, 20, 20),
                            Stroke::NONE,
                            Color32::from_rgb(82, 82, 82),
                        )
                    } else if hovered {
                        (
                            Color32::from_rgb(230, 230, 230),
                            Stroke::NONE,
                            Color32::BLACK,
                        )
                    } else {
                        (Color32::WHITE, Stroke::NONE, Color32::BLACK)
                    }
                }
                BtnStyle::ActiveOutline => (
                    Color32::BLACK,
                    Stroke::new(1.0_f32, Color32::WHITE),
                    Color32::WHITE,
                ),
                BtnStyle::Outline => (
                    Color32::BLACK,
                    Stroke::new(
                        1.0_f32,
                        if hovered {
                            Color32::WHITE
                        } else {
                            Color32::from_rgb(38, 38, 38)
                        },
                    ),
                    if hovered {
                        Color32::WHITE
                    } else {
                        Color32::from_rgb(212, 212, 212)
                    },
                ),
                BtnStyle::OutlineInvert => (
                    if enabled && hovered {
                        Color32::WHITE
                    } else {
                        Color32::BLACK
                    },
                    Stroke::new(
                        1.0_f32,
                        if !enabled {
                            Color32::from_rgb(38, 38, 38)
                        } else if hovered {
                            Color32::WHITE
                        } else {
                            Color32::from_rgb(64, 64, 64)
                        },
                    ),
                    if !enabled {
                        Color32::from_rgb(82, 82, 82)
                    } else if hovered {
                        Color32::BLACK
                    } else {
                        Color32::WHITE
                    },
                ),
                BtnStyle::Ghost => (
                    Color32::TRANSPARENT,
                    Stroke::NONE,
                    if !enabled {
                        Color32::from_rgb(64, 64, 64)
                    } else if hovered {
                        Color32::WHITE
                    } else {
                        Color32::from_rgb(163, 163, 163)
                    },
                ),
            };
            if fill != Color32::TRANSPARENT || stroke != Stroke::NONE {
                ui.painter().rect(rect, Rounding::ZERO, fill, stroke);
            }
            let galley = ui.fonts(|f| f.layout_no_wrap(label.to_owned(), font_id, text_color));
            let text_pos = Pos2::new(
                rect.center().x - galley.size().x * 0.5_f32,
                rect.center().y - galley.size().y * 0.5_f32 + 1.0_f32,
            );
            ui.painter().galley(text_pos, galley, text_color);
        }
        response
    }

    fn ui_menu_item(ui: &mut egui::Ui, label: &str, enabled: bool) -> egui::Response {
        let height = 26.0_f32;
        let width = ui.available_width().max(152.0_f32);
        let (rect, response) = ui.allocate_exact_size(
            Vec2::new(width, height),
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            if hovered {
                ui.painter()
                    .rect_filled(rect, Rounding::ZERO, Color32::from_rgb(23, 23, 23));
            }
            let text_color = if !enabled {
                Color32::from_rgb(82, 82, 82)
            } else if hovered {
                Color32::WHITE
            } else {
                Color32::from_rgb(229, 229, 229)
            };
            let galley = ui.fonts(|f| {
                f.layout_no_wrap(label.to_owned(), egui::FontId::monospace(12.0_f32), text_color)
            });
            let pos = Pos2::new(
                rect.left() + 12.0_f32,
                rect.center().y - galley.size().y * 0.5_f32,
            );
            ui.painter().galley(pos, galley, text_color);
        }
        response
    }

    fn ui_sharp_select<T: Copy + PartialEq>(
        ui: &mut egui::Ui,
        id: egui::Id,
        value: &mut T,
        options: &[(T, &str)],
        enabled: bool,
    ) -> egui::Response {
        let font_id = egui::FontId::proportional(12.0_f32);
        let max_label_w = options
            .iter()
            .map(|(_, label)| {
                ui.fonts(|f| {
                    f.layout_no_wrap((*label).to_owned(), font_id.clone(), Color32::WHITE)
                        .size()
                        .x
                })
            })
            .fold(0.0_f32, f32::max);
        let width = (max_label_w + 40.0_f32).max(168.0_f32);
        let height = 30.0_f32;
        let (rect, mut response) = ui.allocate_exact_size(
            Vec2::new(width, height),
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        let mut is_open = if enabled {
            ui.ctx().data_mut(|d| d.get_temp::<bool>(id).unwrap_or(false))
        } else {
            ui.ctx().data_mut(|d| d.remove::<bool>(id));
            false
        };
        if enabled && response.clicked() {
            is_open = !is_open;
            ui.ctx().data_mut(|d| d.insert_temp(id, is_open));
        }
        if enabled && response.hovered() {
            ui.ctx().set_cursor_icon(CursorIcon::PointingHand);
        }
        let selected_label = options
            .iter()
            .find(|(opt, _)| *opt == *value)
            .map(|(_, label)| *label)
            .unwrap_or("");
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            let fill = if hovered {
                Color32::from_rgb(10, 10, 10)
            } else {
                Color32::BLACK
            };
            let border_color = if !enabled {
                Color32::from_rgb(38, 38, 38)
            } else if is_open {
                Color32::WHITE
            } else if hovered {
                Color32::from_rgb(82, 82, 82)
            } else {
                Color32::from_rgb(38, 38, 38)
            };
            ui.painter().rect(
                rect,
                Rounding::ZERO,
                fill,
                Stroke::new(1.0_f32, border_color),
            );
            let text_color = if !enabled {
                Color32::from_rgb(82, 82, 82)
            } else {
                Color32::from_rgb(229, 229, 229)
            };
            let galley = ui.fonts(|f| {
                f.layout_no_wrap(selected_label.to_owned(), font_id.clone(), text_color)
            });
            let text_pos = Pos2::new(
                rect.left() + 10.0_f32,
                rect.center().y - galley.size().y * 0.5_f32,
            );
            ui.painter().galley(text_pos, galley, text_color);

            let chev_center = Pos2::new(rect.right() - 15.0_f32, rect.center().y);
            let chev_color = if !enabled {
                Color32::from_rgb(82, 82, 82)
            } else if is_open || hovered {
                Color32::WHITE
            } else {
                Color32::from_rgb(163, 163, 163)
            };
            let chev_stroke = Stroke::new(1.25_f32, chev_color);
            if is_open {
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x - 4.0_f32, chev_center.y + 2.0_f32),
                        Pos2::new(chev_center.x, chev_center.y - 2.0_f32),
                    ],
                    chev_stroke,
                );
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x, chev_center.y - 2.0_f32),
                        Pos2::new(chev_center.x + 4.0_f32, chev_center.y + 2.0_f32),
                    ],
                    chev_stroke,
                );
            } else {
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x - 4.0_f32, chev_center.y - 2.0_f32),
                        Pos2::new(chev_center.x, chev_center.y + 2.0_f32),
                    ],
                    chev_stroke,
                );
                ui.painter().line_segment(
                    [
                        Pos2::new(chev_center.x, chev_center.y + 2.0_f32),
                        Pos2::new(chev_center.x + 4.0_f32, chev_center.y - 2.0_f32),
                    ],
                    chev_stroke,
                );
            }
        }
        if is_open {
            let mut close = ui.input(|i| i.key_pressed(egui::Key::Escape));
            let area_resp = egui::Area::new(id.with("popup"))
                .order(egui::Order::Foreground)
                .fixed_pos(Pos2::new(rect.left(), rect.bottom() + 4.0_f32))
                .show(ui.ctx(), |ui| {
                    egui::Frame::none()
                        .fill(Color32::BLACK)
                        .stroke(Stroke::new(1.0_f32, Color32::from_rgb(64, 64, 64)))
                        .inner_margin(egui::Margin::symmetric(0.0_f32, 4.0_f32))
                        .show(ui, |ui| {
                            ui.spacing_mut().item_spacing = Vec2::ZERO;
                            ui.set_min_width(width);
                            for (opt_val, opt_label) in options {
                                let selected = *opt_val == *value;
                                let (row_rect, row_resp) = ui.allocate_exact_size(
                                    Vec2::new(width, 28.0_f32),
                                    Sense::click(),
                                );
                                let row_hovered = row_resp.hovered();
                                if row_hovered {
                                    ui.ctx().set_cursor_icon(CursorIcon::PointingHand);
                                }
                                let row_bg = if selected {
                                    Color32::from_rgb(23, 23, 23)
                                } else if row_hovered {
                                    Color32::from_rgb(10, 10, 10)
                                } else {
                                    Color32::TRANSPARENT
                                };
                                if row_bg != Color32::TRANSPARENT {
                                    ui.painter().rect_filled(row_rect, Rounding::ZERO, row_bg);
                                }
                                let row_text = if selected || row_hovered {
                                    Color32::WHITE
                                } else {
                                    Color32::from_rgb(212, 212, 212)
                                };
                                let galley = ui.fonts(|f| {
                                    f.layout_no_wrap(
                                        (*opt_label).to_owned(),
                                        font_id.clone(),
                                        row_text,
                                    )
                                });
                                let pos = Pos2::new(
                                    row_rect.left() + 10.0_f32,
                                    row_rect.center().y - galley.size().y * 0.5_f32,
                                );
                                ui.painter().galley(pos, galley, row_text);
                                if selected {
                                    let cx = row_rect.right() - 16.0_f32;
                                    let cy = row_rect.center().y;
                                    let chk = Stroke::new(1.25_f32, Color32::WHITE);
                                    ui.painter().line_segment(
                                        [
                                            Pos2::new(cx - 4.0_f32, cy),
                                            Pos2::new(cx - 1.0_f32, cy + 3.0_f32),
                                        ],
                                        chk,
                                    );
                                    ui.painter().line_segment(
                                        [
                                            Pos2::new(cx - 1.0_f32, cy + 3.0_f32),
                                            Pos2::new(cx + 4.5_f32, cy - 3.0_f32),
                                        ],
                                        chk,
                                    );
                                }
                                if row_resp.clicked() {
                                    if *value != *opt_val {
                                        *value = *opt_val;
                                        response.mark_changed();
                                    }
                                    close = true;
                                }
                            }
                        });
                });
            let clicked_outside = !response.clicked()
                && ui.input(|i| {
                    i.pointer.any_pressed()
                        && i.pointer
                            .interact_pos()
                            .map(|pos| !rect.contains(pos) && !area_resp.response.rect.contains(pos))
                            .unwrap_or(false)
                });
            if close || clicked_outside {
                ui.ctx().data_mut(|d| d.insert_temp(id, false));
            }
        }
        response
    }

    fn ui_number_box(
        ui: &mut egui::Ui,
        value: &mut u32,
        range: std::ops::RangeInclusive<u32>,
        enabled: bool,
    ) -> egui::Response {
        let box_size = Vec2::new(80.0_f32, 30.0_f32);
        let (rect, _) = ui.allocate_exact_size(box_size, Sense::hover());
        let hovered = enabled && ui.rect_contains_pointer(rect);
        let bg = if hovered {
            Color32::from_rgb(10, 10, 10)
        } else {
            Color32::BLACK
        };
        ui.painter().rect_filled(rect, Rounding::ZERO, bg);
        let inner_rect = Rect::from_min_max(
            Pos2::new(rect.left() + 8.0_f32, rect.top() + 1.0_f32),
            Pos2::new(rect.right() - 6.0_f32, rect.bottom() - 1.0_f32),
        );
        let mut child = ui.new_child(
            egui::UiBuilder::new()
                .max_rect(inner_rect)
                .layout(egui::Layout::left_to_right(Align::Center)),
        );
        child.set_clip_rect(inner_rect.intersect(ui.clip_rect()));
        child.spacing_mut().interact_size = Vec2::new(0.0_f32, 24.0_f32);
        {
            let v = child.visuals_mut();
            v.extreme_bg_color = Color32::TRANSPARENT;
            v.widgets.inactive.bg_fill = Color32::TRANSPARENT;
            v.widgets.inactive.weak_bg_fill = Color32::TRANSPARENT;
            v.widgets.inactive.bg_stroke = Stroke::NONE;
            v.widgets.hovered.bg_fill = Color32::TRANSPARENT;
            v.widgets.hovered.weak_bg_fill = Color32::TRANSPARENT;
            v.widgets.hovered.bg_stroke = Stroke::NONE;
            v.widgets.active.bg_fill = Color32::TRANSPARENT;
            v.widgets.active.weak_bg_fill = Color32::TRANSPARENT;
            v.widgets.active.bg_stroke = Stroke::NONE;
            let text_col = if enabled {
                Color32::from_rgb(229, 229, 229)
            } else {
                Color32::from_rgb(82, 82, 82)
            };
            v.widgets.inactive.fg_stroke = Stroke::new(1.0_f32, text_col);
            v.widgets.hovered.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
            v.widgets.active.fg_stroke = Stroke::new(1.0_f32, Color32::WHITE);
            v.override_text_color = Some(text_col);
        }
        child.style_mut().override_font_id = Some(egui::FontId::monospace(12.0_f32));
        let resp = child.add_enabled(enabled, egui::DragValue::new(value).range(range));
        let focused = enabled && resp.has_focus();
        let border_color = if focused {
            Color32::WHITE
        } else if hovered || resp.hovered() {
            Color32::from_rgb(82, 82, 82)
        } else {
            Color32::from_rgb(38, 38, 38)
        };
        ui.painter()
            .rect_stroke(rect, Rounding::ZERO, Stroke::new(1.0_f32, border_color));
        resp
    }

    fn ui_sharp_checkbox(
        ui: &mut egui::Ui,
        checked: &mut bool,
        label: &str,
        enabled: bool,
    ) -> egui::Response {
        let box_size = 14.0_f32;
        let font_id = egui::FontId::proportional(12.0_f32);
        let has_label = !label.is_empty();
        let galley = if has_label {
            Some(ui.fonts(|f| {
                f.layout_no_wrap(
                    label.to_owned(),
                    font_id,
                    if !enabled {
                        Color32::from_rgb(82, 82, 82)
                    } else {
                        Color32::from_rgb(212, 212, 212)
                    },
                )
            }))
        } else {
            None
        };
        let total_w = if let Some(ref g) = galley {
            box_size + 8.0_f32 + g.size().x
        } else {
            18.0_f32
        };
        let height = 20.0_f32;
        let (rect, mut response) = ui.allocate_exact_size(
            Vec2::new(total_w, height),
            if enabled {
                Sense::click()
            } else {
                Sense::hover()
            },
        );
        if enabled && response.clicked() {
            *checked = !*checked;
            response.mark_changed();
        }
        if ui.is_rect_visible(rect) {
            let hovered = enabled && response.hovered();
            let box_center = Pos2::new(
                if has_label {
                    rect.left() + box_size * 0.5_f32
                } else {
                    rect.center().x
                },
                rect.center().y,
            );
            let box_rect = Rect::from_center_size(box_center, Vec2::splat(box_size));
            let (fill, border_color) = if *checked {
                if enabled {
                    (Color32::WHITE, Color32::WHITE)
                } else {
                    (Color32::from_rgb(115, 115, 115), Color32::from_rgb(115, 115, 115))
                }
            } else if !enabled {
                (Color32::BLACK, Color32::from_rgb(38, 38, 38))
            } else if hovered {
                (Color32::BLACK, Color32::from_rgb(212, 212, 212))
            } else {
                (Color32::BLACK, Color32::from_rgb(82, 82, 82))
            };
            ui.painter().rect(
                box_rect,
                Rounding::ZERO,
                fill,
                Stroke::new(1.0_f32, border_color),
            );
            if *checked {
                let p1 = Pos2::new(box_rect.left() + 3.0_f32, box_rect.center().y + 0.2_f32);
                let p2 = Pos2::new(box_rect.left() + 5.7_f32, box_rect.bottom() - 3.2_f32);
                let p3 = Pos2::new(box_rect.right() - 2.8_f32, box_rect.top() + 3.4_f32);
                let tick = Stroke::new(1.8_f32, Color32::BLACK);
                ui.painter().line_segment([p1, p2], tick);
                ui.painter().line_segment([p2, p3], tick);
            }
            if let Some(g) = galley {
                let text_color = if !enabled {
                    Color32::from_rgb(82, 82, 82)
                } else if hovered || *checked {
                    Color32::WHITE
                } else {
                    Color32::from_rgb(212, 212, 212)
                };
                let text_pos = Pos2::new(
                    box_rect.right() + 8.0_f32,
                    rect.center().y - g.size().y * 0.5_f32,
                );
                ui.painter().galley(text_pos, g, text_color);
            }
        }
        response
    }

    fn search_field(ui: &mut egui::Ui, value: &mut String, width: f32, hint: &str) {
        let total_w = width.max(60.0_f32);
        let (full_rect, _) =
            ui.allocate_exact_size(Vec2::new(total_w, 30.0_f32), Sense::hover());
        let edit_id = ui.id().with(("search_edit", hint));
        let has_focus = ui.memory(|m| m.has_focus(edit_id));
        let is_hovered = ui.rect_contains_pointer(full_rect);

        let bg_fill = if has_focus {
            Color32::BLACK
        } else if is_hovered {
            Color32::from_rgb(10, 10, 10)
        } else {
            Color32::BLACK
        };
        let border_color = if has_focus {
            Color32::WHITE
        } else if is_hovered {
            Color32::from_rgb(82, 82, 82)
        } else {
            Color32::from_rgb(38, 38, 38)
        };
        ui.painter()
            .rect(full_rect, Rounding::ZERO, bg_fill, Stroke::new(1.0_f32, border_color));

        let icon_color = if has_focus {
            Color32::WHITE
        } else if !value.is_empty() {
            Color32::from_rgb(212, 212, 212)
        } else if is_hovered {
            Color32::from_rgb(163, 163, 163)
        } else {
            Color32::from_rgb(115, 115, 115)
        };
        let icon_center = Pos2::new(full_rect.left() + 13.0_f32, full_rect.center().y - 0.8_f32);
        ui.painter()
            .circle_stroke(icon_center, 4.0_f32, Stroke::new(1.25_f32, icon_color));
        ui.painter().line_segment(
            [
                Pos2::new(icon_center.x + 2.9_f32, icon_center.y + 2.9_f32),
                Pos2::new(icon_center.x + 5.7_f32, icon_center.y + 5.7_f32),
            ],
            Stroke::new(1.25_f32, icon_color),
        );

        let right_pad = if value.is_empty() { 8.0_f32 } else { 29.0_f32 };
        let input_rect = Rect::from_min_max(
            Pos2::new(full_rect.left() + 28.0_f32, full_rect.top() + 1.0_f32),
            Pos2::new(
                (full_rect.right() - right_pad).max(full_rect.left() + 36.0_f32),
                full_rect.bottom() - 1.0_f32,
            ),
        );
        let mut input_ui = ui.new_child(egui::UiBuilder::new().max_rect(input_rect));
        input_ui.set_clip_rect(input_rect);
        let mut edit_resp = None;
        input_ui.with_layout(egui::Layout::left_to_right(Align::Center), |ui| {
            let resp = ui.add(
                egui::TextEdit::singleline(value)
                    .id(edit_id)
                    .frame(false)
                    .font(egui::FontId::monospace(12.0_f32))
                    .hint_text(egui::RichText::new(hint).color(Color32::from_rgb(82, 82, 82)))
                    .text_color(Color32::WHITE)
                    .margin(egui::Margin::ZERO)
                    .desired_width(input_rect.width()),
            );
            edit_resp = Some(resp);
        });

        if !value.is_empty() {
            let clear_rect = Rect::from_min_max(
                Pos2::new(full_rect.right() - 29.0_f32, full_rect.top() + 1.0_f32),
                Pos2::new(full_rect.right() - 1.0_f32, full_rect.bottom() - 1.0_f32),
            );
            let clear_resp = ui
                .interact(clear_rect, edit_id.with("clear"), Sense::click())
                .on_hover_cursor(CursorIcon::PointingHand)
                .on_hover_text("Clear search");
            if clear_resp.hovered() {
                ui.painter()
                    .rect_filled(clear_rect, Rounding::ZERO, Color32::from_rgb(23, 23, 23));
            }
            let x_color = if clear_resp.hovered() {
                Color32::WHITE
            } else {
                Color32::from_rgb(115, 115, 115)
            };
            let c = clear_rect.center();
            let d = 3.5_f32;
            let x_stroke = Stroke::new(1.3_f32, x_color);
            ui.painter()
                .line_segment([Pos2::new(c.x - d, c.y - d), Pos2::new(c.x + d, c.y + d)], x_stroke);
            ui.painter()
                .line_segment([Pos2::new(c.x + d, c.y - d), Pos2::new(c.x - d, c.y + d)], x_stroke);
            if clear_resp.clicked() {
                value.clear();
                if let Some(resp) = edit_resp {
                    resp.request_focus();
                }
            }
        }
    }

    fn label_with_trailing(
        ui: &mut egui::Ui,
        trailing: egui::RichText,
        trailing_font: egui::FontId,
        label: egui::Label,
    ) -> egui::Response {
        let width = ui.fonts(|fonts| {
            fonts
                .layout_no_wrap(trailing.text().to_owned(), trailing_font, Color32::WHITE)
                .size()
                .x
        });
        let label_width =
            (ui.available_width() - width - ui.spacing().item_spacing.x - 8.0).max(0.0);
        let response = ui
            .allocate_ui_with_layout(
                Vec2::new(label_width, ui.spacing().interact_size.y),
                egui::Layout::left_to_right(Align::Center),
                |ui| {
                    ui.set_width(label_width);
                    ui.add(label)
                },
            )
            .inner;
        ui.label(trailing);
        response
    }

    fn ui_segmented<T: Copy + PartialEq>(
        ui: &mut egui::Ui,
        current: &mut T,
        options: &[(T, String)],
        height: f32,
    ) {
        let font_id = egui::FontId::proportional(12.0_f32);
        let widths: Vec<f32> = options
            .iter()
            .map(|(_, label)| {
                let g =
                    ui.fonts(|f| f.layout_no_wrap(label.clone(), font_id.clone(), Color32::WHITE));
                g.size().x + 22.0_f32
            })
            .collect();
        let total_w: f32 = widths.iter().sum();
        let (full, _) = ui.allocate_exact_size(Vec2::new(total_w, height), Sense::hover());

        let mut x = full.left();
        for (idx, (val, label)) in options.iter().enumerate() {
            let w = widths[idx];
            let rect = Rect::from_min_size(Pos2::new(x, full.top()), Vec2::new(w, height));
            let resp = ui.interact(rect, ui.id().with(("seg", idx)), Sense::click());
            let active = *current == *val;
            if resp.clicked() {
                *current = *val;
            }
            if ui.is_rect_visible(rect) {
                let fill = if active { Color32::WHITE } else { Color32::BLACK };
                let fg = if active {
                    Color32::BLACK
                } else if resp.hovered() {
                    Color32::WHITE
                } else {
                    Color32::from_rgb(163, 163, 163)
                };
                ui.painter().rect_filled(rect, Rounding::ZERO, fill);
                let g = ui.fonts(|f| f.layout_no_wrap(label.clone(), font_id.clone(), fg));
                let pos = Pos2::new(
                    rect.center().x - g.size().x * 0.5_f32,
                    rect.center().y - g.size().y * 0.5_f32 + 1.0_f32,
                );
                ui.painter().galley(pos, g, fg);
            }
            x += w;
        }
        ui.painter().rect_stroke(
            full,
            Rounding::ZERO,
            Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38)),
        );
    }

    fn ui_resource_slider(
        ui: &mut egui::Ui,
        value: &mut u32,
        min_v: u32,
        max_v: u32,
        step: u32,
        snap_max_from: u32,
        label: String,
        width: f32,
        height: f32,
    ) -> egui::Response {
        let (rect, resp) =
            ui.allocate_exact_size(Vec2::new(width, height), Sense::click_and_drag());
        if resp.hovered() || resp.dragged() {
            ui.ctx().set_cursor_icon(CursorIcon::ResizeHorizontal);
        }
        if resp.clicked() || resp.dragged() {
            if let Some(pos) = resp.interact_pointer_pos() {
                let t = ((pos.x - rect.left()) / rect.width().max(1.0_f32))
                    .clamp(0.0_f32, 1.0_f32);
                let step_f = step.max(1) as f32;
                let raw = min_v as f32 + t * ((max_v - min_v) as f32);
                let snapped = (((raw / step_f).round() as u32) * step.max(1)).clamp(min_v, max_v);
                *value = if snapped >= snap_max_from {
                    max_v
                } else {
                    snapped
                };
            }
        }
        if ui.is_rect_visible(rect) {
            let active = resp.hovered() || resp.dragged();
            let border = if active {
                Color32::WHITE
            } else {
                Color32::from_rgb(38, 38, 38)
            };
            ui.painter().rect(
                rect,
                Rounding::ZERO,
                Color32::BLACK,
                Stroke::new(1.0_f32, border),
            );
            let frac =
                ((*value - min_v) as f32 / (max_v - min_v).max(1) as f32).clamp(0.0_f32, 1.0_f32);
            let fill_w = (rect.width() - 2.0_f32).max(0.0_f32) * frac;
            if fill_w > 0.5_f32 {
                let fill_rect = Rect::from_min_size(
                    Pos2::new(rect.left() + 1.0_f32, rect.top() + 1.0_f32),
                    Vec2::new(fill_w, (rect.height() - 2.0_f32).max(0.0_f32)),
                );
                ui.painter().rect_filled(
                    fill_rect,
                    Rounding::ZERO,
                    Color32::from_rgb(31, 31, 31),
                );
            }
            let font_id = egui::FontId::monospace(11.5_f32);
            let fg = if active {
                Color32::WHITE
            } else {
                Color32::from_rgb(229, 229, 229)
            };
            let g = ui.fonts(|f| f.layout_no_wrap(label, font_id, fg));
            let pos = Pos2::new(
                rect.center().x - g.size().x * 0.5_f32,
                rect.center().y - g.size().y * 0.5_f32 + 1.5_f32,
            );
            ui.painter().galley(pos, g, fg);
        }
        resp
    }

    fn fit_text_with_ellipsis(
        ui: &egui::Ui,
        text: &str,
        font: &egui::FontId,
        max_width: f32,
    ) -> Option<String> {
        if max_width < 18.0 {
            return None;
        }
        let full_w = ui.fonts(|f| f.layout_no_wrap(text.to_owned(), font.clone(), Color32::WHITE).size().x);
        if full_w <= max_width {
            return Some(text.to_owned());
        }
        let chars: Vec<char> = text.chars().collect();
        if chars.len() <= 3 {
            return None;
        }
        let mut lo = 1usize;
        let mut hi = chars.len();
        let mut best: Option<String> = None;
        while lo <= hi {
            let mid = (lo + hi) / 2;
            let mut candidate: String = chars[..mid].iter().collect();
            candidate.push_str("...");
            let w = ui.fonts(|f| {
                f.layout_no_wrap(candidate.clone(), font.clone(), Color32::WHITE)
                    .size()
                    .x
            });
            if w <= max_width {
                best = Some(candidate);
                lo = mid + 1;
            } else {
                if mid == 0 {
                    break;
                }
                hi = mid - 1;
            }
        }
        best
    }

    fn draw_treemap_panel(&mut self, ui: &mut egui::Ui, full_avail: Rect) {
        if self.report.is_none() {
            return;
        }

        let legend_font = egui::FontId::monospace(10.5);
        let legend_fg = Color32::from_rgb(163, 163, 163);
        let mut legend = Vec::with_capacity(CATEGORY_LEGEND.len());
        let mut x = 8.0;
        let mut y = 29.0;
        for (label, color) in CATEGORY_LEGEND {
            let galley = ui.fonts(|fonts| {
                fonts.layout_no_wrap(label.to_owned(), legend_font.clone(), legend_fg)
            });
            let item_width = 13.0 + galley.size().x;
            if x > 8.0 && x + item_width + 8.0 > full_avail.width() {
                x = 8.0;
                y += 16.0;
            }
            legend.push((Vec2::new(x, y), galley, color));
            x += item_width + 12.0;
        }
        let legend_height = y + 11.0;
        let (avail, footer_rect) = if full_avail.height() > legend_height + 28.0 {
            let split = full_avail.bottom() - legend_height;
            (
                Rect::from_min_max(full_avail.min, Pos2::new(full_avail.right(), split)),
                Some(Rect::from_min_max(
                    Pos2::new(full_avail.left(), split),
                    full_avail.max,
                )),
            )
        } else {
            (full_avail, None)
        };

        if self.last_cam_zoom_node != self.zoom_node_id {
            self.cam_zoom = 1.0;
            self.cam_pan_x = 0.0;
            self.cam_pan_y = 0.0;
            self.last_cam_zoom_node = self.zoom_node_id;
        }
        self.cam_zoom = self.cam_zoom.clamp(1.0, 50_000.0);
        let (cx, cy) = clamp_cam_pan_f64(self.cam_pan_x, self.cam_pan_y, avail.size(), self.cam_zoom);
        self.cam_pan_x = cx;
        self.cam_pan_y = cy;

        let resp = ui.interact(
            avail,
            ui.id().with("treemap_canvas"),
            Sense::click_and_drag(),
        );
        let pointer_hover = ui.input(|i| i.pointer.hover_pos());
        let pointer_in_map = pointer_hover.is_some_and(|p| avail.contains(p));
        if resp.hovered() || pointer_in_map {
            let (raw_y, smooth_y, pinch) = ui.input(|i| {
                (i.raw_scroll_delta.y, i.smooth_scroll_delta.y, i.zoom_delta())
            });
            let scroll_y = if raw_y.abs() > 0.01_f32 {
                raw_y as f64
            } else if smooth_y.abs() > 0.01_f32 {
                smooth_y as f64
            } else {
                0.0
            };
            let factor = if (pinch - 1.0_f32).abs() > 0.001_f32 {
                (pinch as f64).clamp(0.72, 1.45)
            } else if scroll_y.abs() > 0.01 {
                (1.0 + scroll_y * 0.0055).clamp(0.68, 1.45)
            } else {
                1.0
            };
            if (factor - 1.0).abs() > 0.0001 {
                let old_zoom = self.cam_zoom;
                let mut new_zoom = (old_zoom * factor).clamp(1.0, 50_000.0);
                if factor < 1.0 && new_zoom <= 1.02 {
                    new_zoom = 1.0;
                    self.cam_pan_x = 0.0;
                    self.cam_pan_y = 0.0;
                } else {
                    let cursor = pointer_hover.unwrap_or_else(|| avail.center());
                    let local_x = (cursor.x - avail.min.x) as f64;
                    let local_y = (cursor.y - avail.min.y) as f64;
                    let ratio = new_zoom / old_zoom;
                    let new_pan_x = local_x - (local_x - self.cam_pan_x) * ratio;
                    let new_pan_y = local_y - (local_y - self.cam_pan_y) * ratio;
                    let (ncx, ncy) = clamp_cam_pan_f64(new_pan_x, new_pan_y, avail.size(), new_zoom);
                    self.cam_pan_x = ncx;
                    self.cam_pan_y = ncy;
                }
                self.cam_zoom = new_zoom;
            }
        }

        if self.cam_zoom > 1.0 {
            if resp.dragged_by(egui::PointerButton::Primary) {
                ui.ctx().set_cursor_icon(CursorIcon::Grabbing);
                let delta = resp.drag_delta();
                let (ncx, ncy) = clamp_cam_pan_f64(
                    self.cam_pan_x + delta.x as f64,
                    self.cam_pan_y + delta.y as f64,
                    avail.size(),
                    self.cam_zoom,
                );
                self.cam_pan_x = ncx;
                self.cam_pan_y = ncy;
            } else if resp.hovered() {
                ui.ctx().set_cursor_icon(CursorIcon::Grab);
            }
        }

        let pan_dx = self.cached_cam_pan_x - self.cam_pan_x;
        let pan_dy = self.cached_cam_pan_y - self.cam_pan_y;
        let cur_ram_cap = ram_limit_mb();
        let cam_changed = self.cached_zoom_id != self.zoom_node_id
            || self.cached_report_gen != self.report_gen
            || self.cached_ram_cap != cur_ram_cap
            || self.cached_bounds != avail
            || ((self.cached_cam_zoom - self.cam_zoom) / self.cam_zoom.max(1.0)).abs() > 0.00005
            || (pan_dx * pan_dx + pan_dy * pan_dy) > 0.01;
        if cam_changed {
            let report_ref = self.report.as_ref().unwrap();
            let v_min_x = avail.min.x as f64 + self.cam_pan_x;
            let v_min_y = avail.min.y as f64 + self.cam_pan_y;
            let v_w = (avail.size().x as f64) * self.cam_zoom;
            let v_h = (avail.size().y as f64) * self.cam_zoom;
            self.cached_tiles = compute_treemap_viewport_f64(
                report_ref,
                self.zoom_node_id,
                v_min_x,
                v_min_y,
                v_w,
                v_h,
                avail,
                32,
            );
            self.cached_report_gen = self.report_gen;
            self.cached_ram_cap = cur_ram_cap;
            self.cached_zoom_id = self.zoom_node_id;
            self.cached_bounds = avail;
            self.cached_cam_zoom = self.cam_zoom;
            self.cached_cam_pan_x = self.cam_pan_x;
            self.cached_cam_pan_y = self.cam_pan_y;
        }

        let painter = ui.painter().with_clip_rect(avail);
        painter.rect_filled(avail, Rounding::ZERO, Color32::BLACK);

        if self.protected_tiles_gen != self.report_gen || self.protected_tiles.len() > 16_384 {
            self.protected_tiles.clear();
            self.protected_tiles_gen = self.report_gen;
        }
        let pointer_pos = ui.input(|i| i.pointer.hover_pos())
            .filter(|p| avail.contains(*p));
        let mut hovered_tile_idx: Option<usize> = None;
        if let Some(p) = pointer_pos {
            for (idx, tile) in self.cached_tiles.iter().enumerate().rev() {
                if tile.rect.contains(p) {
                    hovered_tile_idx = Some(idx);
                    break;
                }
            }
        }
        let hovered_node_id = hovered_tile_idx.map(|i| self.cached_tiles[i].node_id);

        {
            let report_ref = self.report.as_ref().unwrap();
            let active_ext = self.ext_filter.as_deref();
            let search_active =
                !self.search_cache_query.is_empty() && self.search_pending.is_empty();
            let has_filter = active_ext.is_some() || search_active;

            for (idx, tile) in self.cached_tiles.iter().enumerate() {
                let selected = !tile.is_aggregate && self.selected_nodes.contains(&tile.node_id);
                let active = !tile.is_aggregate && self.active_node == Some(tile.node_id);
                let is_hov = hovered_tile_idx == Some(idx);

                let ext_match = active_ext
                    .map(|ext| node_matches_ext(report_ref, tile.node_id, ext))
                    .unwrap_or(true);
                let search_match = if search_active {
                    node_matches_search(
                        report_ref,
                        tile.node_id,
                        self.zoom_node_id,
                        &self.search_match_ids,
                        &self.search_ancestor_ids,
                    )
                } else {
                    true
                };
                let is_match = ext_match && search_match;

                let min_dim = tile.rect.width().min(tile.rect.height());
                let seam = ((min_dim - 6.0_f32) * 0.125_f32).clamp(0.0_f32, 0.5_f32);
                let block = if seam > 0.05_f32 {
                    tile.rect.shrink(seam)
                } else {
                    tile.rect
                };
                if block.width() < 0.5_f32 || block.height() < 0.5_f32 {
                    continue;
                }

                let protected = self.protected_tiles
                    .entry(tile.node_id)
                    .or_insert_with(|| protected_node_reason(report_ref, tile.node_id))
                    .is_some();
                let base_color = if protected {
                    lerp_color32(PROTECTED_COLOR, Color32::BLACK, 0.55)
                } else {
                    tile.color
                };
                let raw_fill = if tile.is_aggregate {
                    lerp_color32(base_color, Color32::BLACK, 0.26_f32)
                } else {
                    base_color
                };
                let fill_color = if is_match {
                    raw_fill
                } else {
                    lerp_color32(Color32::BLACK, raw_fill, 0.24_f32)
                };

                if block.width() >= 10.0_f32 && block.height() >= 10.0_f32 && is_match {
                    let (top, mid, bot) = if !tile.is_aggregate {
                        (
                            lerp_color32(fill_color, Color32::WHITE, 0.11_f32),
                            lerp_color32(fill_color, Color32::WHITE, 0.02_f32),
                            lerp_color32(fill_color, Color32::BLACK, 0.16_f32),
                        )
                    } else {
                        (
                            lerp_color32(fill_color, Color32::WHITE, 0.05_f32),
                            fill_color,
                            lerp_color32(fill_color, Color32::BLACK, 0.10_f32),
                        )
                    };
                    paint_gradient_rect(&painter, block, top, mid, bot);
                    painter.rect_stroke(
                        block.shrink(0.5_f32),
                        Rounding::ZERO,
                        Stroke::new(1.0_f32, lerp_color32(fill_color, Color32::WHITE, 0.11_f32)),
                    );
                } else {
                    painter.rect_filled(block, Rounding::ZERO, fill_color);
                }

                if selected || active {
                    painter.rect_stroke(
                        block.shrink(1.0_f32),
                        Rounding::ZERO,
                        Stroke::new(2.0_f32, Color32::WHITE),
                    );
                } else if is_hov
                    || (has_filter && is_match && block.width() >= 6.0_f32 && block.height() >= 6.0_f32)
                {
                    painter.rect_stroke(
                        block.shrink(0.75_f32),
                        Rounding::ZERO,
                        Stroke::new(1.5_f32, Color32::WHITE),
                    );
                }

                let vis_block = block.intersect(avail);
                let label_rect = vis_block.shrink2(Vec2::new(6.0, 4.0));
                if label_rect.width() >= 28.0 && label_rect.height() >= 16.0 {
                    let node = &report_ref.nodes[tile.node_id as usize];
                    let font = egui::FontId::monospace(10.5);
                    let fg = if protected {
                        PROTECTED_TEXT
                    } else if is_match {
                        Color32::WHITE
                    } else {
                        Color32::from_white_alpha(95)
                    };
                    let node_name = report_ref.node_name(tile.node_id);
                    let (name_line, size_val) = if tile.is_aggregate {
                        (
                            format!("{node_name} (+{} items)", tile.hidden_count),
                            tile.hidden_bytes,
                        )
                    } else {
                        (node_name.to_string(), node.size)
                    };
                    let two_lines = label_rect.height() >= 30.0;
                    let primary = if two_lines {
                        name_line
                    } else {
                        format!("{} ({})", name_line, format_bytes(size_val))
                    };
                    let paint_line = |text, pos, color| {
                        let mut job = egui::text::LayoutJob::simple(
                            text,
                            font.clone(),
                            color,
                            label_rect.width(),
                        );
                        job.wrap.max_rows = 1;
                        job.wrap.break_anywhere = true;
                        let galley = ui.fonts(|fonts| fonts.layout_job(job));
                        painter.galley(pos, galley, color);
                    };
                    paint_line(primary, label_rect.min, fg);
                    if two_lines {
                        let size_color = if protected { PROTECTED_TEXT } else { Color32::from_white_alpha(if is_match { 195 } else { 70 }) };
                        paint_line(
                            format_bytes(size_val),
                            label_rect.min + Vec2::new(0.0, 14.0),
                            size_color,
                        );
                    }
                }
            }
        }

        if resp.hovered() && ui.input(|i| i.pointer.secondary_pressed()) {
            let pos = ui
                .input(|i| i.pointer.interact_pos().or_else(|| i.pointer.latest_pos()))
                .unwrap_or_else(|| resp.rect.center());
            if let Some(nid) = hovered_node_id {
                self.reveal_in_tree(nid);
                self.open_node_context_menu(ui.ctx(), pos, nid);
            } else {
                self.open_workspace_context_menu(ui.ctx(), pos);
            }
        }

        let mut clicked_node: Option<(u32, bool)> = None;
        let mut hover_summary: Option<String> = None;
        let mut hovered_protected = false;
        if let Some(tile_idx) = hovered_tile_idx {
            let tile = &self.cached_tiles[tile_idx];
            let nid = tile.node_id;
            let report_ref = self.report.as_ref().unwrap();
            let node = &report_ref.nodes[nid as usize];
            let rel = report_ref.node_rel_path(nid);
            let protection = protected_node_reason(report_ref, nid);
            hovered_protected = protection.is_some();
            let cat = if let Some(reason) = protection
            {
                reason
            } else if node.is_dir {
                "Folder"
            } else {
                category_name(report_ref.node_ext(nid))
            };
            hover_summary = if tile.is_aggregate {
                Some(format!(
                    "{rel} · +{} smaller items ({}) · {cat}",
                    tile.hidden_count,
                    format_bytes(tile.hidden_bytes)
                ))
            } else {
                Some(format!("{rel} · {} · {cat}", format_bytes(node.size)))
            };

            if resp.double_clicked() {
                clicked_node = Some((nid, true));
            } else if resp.clicked() {
                clicked_node = Some((nid, false));
            }
        }



        if let Some((nid, is_double)) = clicked_node {
            let (is_dir, parent) = {
                let n = &self.report.as_ref().unwrap().nodes[nid as usize];
                (n.is_dir, n.parent)
            };
            if is_double {
                if is_dir {
                    self.zoom_node_id = nid;
                    self.expanded_dirs.insert(nid);
                    self.tree_rows_key = None;
                    self.active_node = Some(nid);
                } else if parent != NO_PARENT {
                    self.zoom_node_id = parent;
                    self.expanded_dirs.insert(parent);
                    self.tree_rows_key = None;
                }
            } else {
                if parent != NO_PARENT {
                    if self.selected_nodes.contains(&nid) {
                        self.selected_nodes.remove(&nid);
                    } else {
                        self.selected_nodes.insert(nid);
                    }
                }
                self.reveal_in_tree(nid);
            }
        }

        if let Some(f_rect) = footer_rect {
            let fp = ui.painter().with_clip_rect(f_rect);
            fp.rect_filled(f_rect, Rounding::ZERO, Color32::BLACK);
            fp.line_segment(
                [f_rect.left_top(), f_rect.right_top()],
                Stroke::new(1.0_f32, Color32::from_rgb(24, 24, 24)),
            );

            let hint_text = hover_summary
                .as_deref()
                .unwrap_or("Click tile to select · Scroll to zoom · Drag to pan · Double-click folder");
            let hint_fg = if hovered_protected {
                PROTECTED_TEXT
            } else if hover_summary.is_some() {
                Color32::from_rgb(228, 228, 228)
            } else {
                Color32::from_rgb(150, 150, 150)
            };
            if let Some(fitted) =
                Self::fit_text_with_ellipsis(ui, hint_text, &legend_font, f_rect.width() - 16.0)
            {
                let galley = ui.fonts(|fonts| fonts.layout_no_wrap(fitted, legend_font, hint_fg));
                let pos = f_rect.min + Vec2::new(8.0, 11.0 - galley.size().y * 0.5);
                fp.galley(pos, galley, hint_fg);
            }
            for (offset, galley, color) in legend {
                let pos = f_rect.min + offset;
                let swatch = Rect::from_min_size(pos - Vec2::new(0.0, 4.0), Vec2::splat(8.0));
                fp.rect_filled(swatch, Rounding::ZERO, color);
                let text_pos = pos + Vec2::new(13.0, -galley.size().y * 0.5);
                fp.galley(text_pos, galley, legend_fg);
            }
        }
    }
}

fn collect_visible_tree_rows(
    report: &ScanReport,
    expanded_dirs: &HashSet<u32>,
    node_id: u32,
    depth: usize,
    cap: usize,
    out: &mut Vec<(u32, usize)>,
) {
    out.push((node_id, depth));
    if out.len() >= cap {
        return;
    }
    let node = &report.nodes[node_id as usize];
    if node.is_dir && expanded_dirs.contains(&node_id) {
        for &cid in report.node_children(node_id) {
            collect_visible_tree_rows(report, expanded_dirs, cid, depth + 1, cap, out);
            if out.len() >= cap {
                break;
            }
        }
    }
}

impl eframe::App for QuotaApp {
    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        if let Some(c) = &self.counters {
            c.request_cancel();
        }
        if let Some(progress) = &self.duplicate_progress {
            progress.cancelled.store(true, Ordering::Relaxed);
        }
        if let Some(cancel) = &self.cleanup_cancel {
            cancel.store(true, Ordering::Relaxed);
        }
        self.fs_watcher = None;
        std::mem::forget(self.report.take());
        std::mem::forget(self.dup_report.take());
        std::mem::forget(std::mem::take(&mut self.cached_tiles));
    }

    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if !self.title_bar_initialized {
            self.title_bar_initialized = true;
            apply_dark_title_bar();
        }

        if let Some(drives) = self.drive_refresh.as_ref().and_then(|rx| rx.try_recv().ok()) {
            if self.target_path.is_empty() {
                self.target_path = drives.first().map(|drive| drive.root.clone()).unwrap_or_default();
            }
            self.drives = drives;
            self.drive_refresh = None;
        }
        self.poll_worker(ctx);
        if self.busy {
            let interval = if self.counters.is_some() { 100 } else { 33 };
            ctx.request_repaint_after(std::time::Duration::from_millis(interval));
        }

        let dropped_dir = ctx.input(|i| {
            i.raw
                .dropped_files
                .iter()
                .filter_map(|f| f.path.clone())
                .find(|p| p.is_dir())
        });
        if let Some(dir) = dropped_dir {
            self.start_scan(dir);
        }

        let screen_rect = ctx.screen_rect();
        let is_dragging = ctx.input(|i| !i.raw.hovered_files.is_empty());
        egui::CentralPanel::default()
            .frame(egui::Frame::none().fill(Color32::BLACK).inner_margin(8.0))
            .show(ctx, |ui| {
                let frame_rect = ui.max_rect().intersect(screen_rect);
                let frame_color = if is_dragging {
                    Color32::WHITE
                } else {
                    Color32::from_rgb(38, 38, 38)
                };
                ui.painter()
                    .rect_stroke(frame_rect, Rounding::ZERO, Stroke::new(1.0_f32, frame_color));
                let inner = frame_rect.shrink(1.0_f32);
                let mut ui = ui.new_child(egui::UiBuilder::new().max_rect(inner));
                ui.set_clip_rect(inner);

                // Header
                ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 48.0),
                    egui::Layout::left_to_right(Align::Center),
                    |ui| {
                    ui.set_min_height(48.0);
                    ui.add_space(16.0);
                    let title_font = if self.has_serif {
                        egui::FontId::new(24.0, FontFamily::Name("EditorialSerif".into()))
                    } else {
                        egui::FontId::proportional(22.0)
                    };
                    ui.label(egui::RichText::new("Quota").font(title_font).color(Color32::WHITE));

                    ui.with_layout(egui::Layout::right_to_left(Align::Center).with_main_wrap(true), |ui| {
                        ui.add_space(16.0);
                        if Self::ui_button(ui, "Browse Folder", BtnStyle::OutlineInvert, !self.busy, 32.0)
                            .clicked()
                        {
                            if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                                self.start_scan(folder);
                            }
                        }

                        if !self.elevated {
                            let admin_resp = Self::ui_button(
                                ui,
                                "Admin (MFT)",
                                BtnStyle::Outline,
                                !self.busy,
                                32.0,
                            );
                            let admin_clicked = admin_resp.clicked();
                            admin_resp.on_hover_text(
                                "Relaunch Quota as Administrator for fast NTFS $MFT drive scans. Note: Windows UIPI blocks non-elevated PrintScreen tools while elevated (Win+Shift+S still works).",
                            );
                            if admin_clicked {
                                let target = if self.report.is_some() && !self.target_path.is_empty()
                                {
                                    Some(self.target_path.as_str())
                                } else {
                                    None
                                };
                                match relaunch_as_admin(target) {
                                    Ok(()) => {
                                        if let Some(c) = &self.counters {
                                            c.request_cancel();
                                        }
                                        ctx.send_viewport_cmd(egui::ViewportCommand::Close);
                                    }
                                    Err(err) => {
                                        self.push_log(err);
                                    }
                                }
                            }
                        }

                        if !self.target_path.is_empty()
                            && Self::ui_button(ui, "Rescan", BtnStyle::Ghost, !self.busy, 32.0)
                                .clicked()
                        {
                            let p = PathBuf::from(&self.target_path);
                            if p.is_dir() {
                                self.start_scan(p);
                            }
                        }

                        let drives = self.drives.clone();
                        for d in drives.into_iter().rev() {
                            let active = self.target_path == d.root;
                            let style = if active {
                                BtnStyle::ActiveOutline
                            } else {
                                BtnStyle::Outline
                            };
                            let lbl = if d.total_bytes > 0 {
                                format!("{} ({} free)", d.root, format_bytes(d.free_bytes))
                            } else {
                                d.root.clone()
                            };
                            if Self::ui_button(ui, &lbl, style, !self.busy, 32.0).clicked() {
                                self.start_scan(PathBuf::from(&d.root));
                            }
                        }
                    });
                });

                Self::draw_hline(&mut ui, Color32::from_rgb(38, 38, 38));

                // Toolbar
                let mut export_action: Option<ExportAction> = None;
                ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 44.0),
                    egui::Layout::left_to_right(Align::Center).with_main_wrap(true),
                    |ui| {
                    ui.set_min_height(44.0);
                    ui.add_space(16.0);
                    let (ext_tab_lbl, large_tab_lbl, dup_tab_lbl) =
                        if let Some(report) = &self.report {
                            let d_count = self
                                .dup_report
                                .as_ref()
                                .map(|d| d.groups.len())
                                .unwrap_or(0);
                            (
                                format!("Extensions ({})", report.extensions.len()),
                                format!("Large Files ({})", report.largest_files.len()),
                                format!("Duplicates ({d_count})"),
                            )
                        } else {
                            (
                                "Extensions".to_string(),
                                "Large Files".to_string(),
                                "Duplicates".to_string(),
                            )
                        };
                    Self::ui_segmented(
                        ui,
                        &mut self.tab,
                        &[
                            (ViewTab::Treemap, "Treemap".to_string()),
                            (ViewTab::Extensions, ext_tab_lbl),
                            (ViewTab::LargeFiles, large_tab_lbl),
                            (ViewTab::Duplicates, dup_tab_lbl),
                            (ViewTab::Cleanup, "Cleanup".to_string()),
                        ],
                        32.0,
                    );

                    let recycle_lbl = if self.permanent_delete {
                        "Delete: Permanent"
                    } else {
                        "Delete: Recycle Bin"
                    };
                    if Self::ui_button(
                        ui,
                        recycle_lbl,
                        if self.permanent_delete {
                            BtnStyle::ActiveOutline
                        } else {
                            BtnStyle::Outline
                        },
                        !self.busy || self.duplicate_progress.is_some(),
                        32.0,
                    )
                    .clicked()
                    {
                        self.permanent_delete = !self.permanent_delete;
                    }

                    let any_capped = self.disk_limit_mbps < 1010
                        || self.cpu_limit_pct < 100
                        || self.ram_limit_mb < 2048;
                    let res_resp = Self::ui_button(
                        ui,
                        "Resources",
                        if any_capped {
                            BtnStyle::ActiveOutline
                        } else {
                            BtnStyle::Outline
                        },
                        true,
                        32.0,
                    );
                    let resources_popup_id = ui.make_persistent_id("resources_popup");
                    if res_resp.clicked() {
                        ui.memory_mut(|m| m.toggle_popup(resources_popup_id));
                    }
                    let mut should_save_res = false;
                    egui::popup_below_widget(
                        ui,
                        resources_popup_id,
                        &res_resp,
                        egui::PopupCloseBehavior::CloseOnClickOutside,
                        |ui| {
                            ui.spacing_mut().item_spacing = Vec2::new(8.0_f32, 0.0_f32);
                            ui.set_min_width(228.0_f32);
                            ui.horizontal(|ui| {
                                ui.label(
                                    egui::RichText::new("Resource Limits")
                                        .size(11.5_f32)
                                        .color(Color32::WHITE)
                                        .strong(),
                                );
                                if any_capped {
                                    ui.with_layout(
                                        egui::Layout::right_to_left(Align::Center),
                                        |ui| {
                                            if Self::ui_button(
                                                ui,
                                                "Reset Max",
                                                BtnStyle::Ghost,
                                                true,
                                                20.0_f32,
                                            )
                                            .clicked()
                                            {
                                                self.disk_limit_mbps = 1020;
                                                self.cpu_limit_pct = 100;
                                                self.ram_limit_mb = 2048;
                                                disk_limiter().set_limit_mbps(1020);
                                                set_cpu_limit_pct(100);
                                                set_ram_limit_mb(2048);
                                                self.cached_zoom_id = u32::MAX;
                                                should_save_res = true;
                                            }
                                        },
                                    );
                                }
                            });
                            ui.add_space(8.0_f32);

                            let prev_disk = self.disk_limit_mbps;
                            let disk_lbl = if self.disk_limit_mbps >= 1010 {
                                "Disk: Max".to_string()
                            } else {
                                format!("Disk: {} MB/s", self.disk_limit_mbps)
                            };
                            let d_resp = Self::ui_resource_slider(
                                ui,
                                &mut self.disk_limit_mbps,
                                20,
                                1020,
                                10,
                                1010,
                                disk_lbl,
                                228.0_f32,
                                28.0_f32,
                            );
                            if self.disk_limit_mbps != prev_disk {
                                disk_limiter().set_limit_mbps(self.disk_limit_mbps);
                                if !d_resp.dragged() {
                                    should_save_res = true;
                                }
                            }
                            if d_resp.drag_stopped() {
                                should_save_res = true;
                            }
                            d_resp.on_hover_text("Limit disk read throughput (20–1000 MB/s or Max)");

                            ui.add_space(6.0_f32);
                            let prev_cpu = self.cpu_limit_pct;
                            let cpu_lbl = if self.cpu_limit_pct >= 100 {
                                "CPU: Max".to_string()
                            } else {
                                format!("CPU: {}%", self.cpu_limit_pct)
                            };
                            let c_resp = Self::ui_resource_slider(
                                ui,
                                &mut self.cpu_limit_pct,
                                10,
                                100,
                                5,
                                100,
                                cpu_lbl,
                                228.0_f32,
                                28.0_f32,
                            );
                            if self.cpu_limit_pct != prev_cpu {
                                set_cpu_limit_pct(self.cpu_limit_pct);
                                if !c_resp.dragged() {
                                    should_save_res = true;
                                }
                            }
                            if c_resp.drag_stopped() {
                                should_save_res = true;
                            }
                            c_resp.on_hover_text(
                                "Cap worker thread count and OS process priority (10–100%)",
                            );

                            ui.add_space(6.0_f32);
                            let prev_ram = self.ram_limit_mb;
                            let ram_lbl = if self.ram_limit_mb >= 2048 {
                                "RAM: Max".to_string()
                            } else {
                                format!("RAM: {} MB", self.ram_limit_mb)
                            };
                            let r_resp = Self::ui_resource_slider(
                                ui,
                                &mut self.ram_limit_mb,
                                128,
                                2048,
                                128,
                                2048,
                                ram_lbl,
                                228.0_f32,
                                28.0_f32,
                            );
                            if self.ram_limit_mb != prev_ram {
                                set_ram_limit_mb(self.ram_limit_mb);
                                self.cached_zoom_id = u32::MAX;
                                if !r_resp.dragged() {
                                    should_save_res = true;
                                    trim_working_set();
                                }
                            }
                            if r_resp.drag_stopped() {
                                should_save_res = true;
                                trim_working_set();
                            }
                            r_resp.on_hover_text(
                                "Cap tile/tree caches & trim Windows working set (128–2048 MB)",
                            );

                            ui.add_space(6.0);
                            if Self::ui_sharp_checkbox(ui, &mut self.live_scan, "Live scanning", true)
                                .on_hover_text("Watch for new file changes after a scan. Use Rescan to pick up changes made while live scanning was off.")
                                .changed()
                            {
                                self.update_fs_watcher(ctx);
                                should_save_res = true;
                            }
                        },
                    );
                    if should_save_res {
                        save_resource_settings(ResourceSettings {
                            disk_limit_mbps: self.disk_limit_mbps,
                            cpu_limit_pct: self.cpu_limit_pct,
                            ram_limit_mb: self.ram_limit_mb,
                            live_scan: self.live_scan,
                        });
                    }

                    let exp_resp = Self::ui_button(
                        ui,
                        "Export",
                        BtnStyle::Outline,
                        (!self.busy || self.duplicate_progress.is_some()) && self.report.is_some(),
                        32.0,
                    );
                    let export_popup_id = ui.make_persistent_id("export_popup");
                    if exp_resp.clicked() {
                        ui.memory_mut(|m| m.toggle_popup(export_popup_id));
                    }
                    let has_dups = self
                        .dup_report
                        .as_ref()
                        .is_some_and(|d| !d.groups.is_empty());
                    let has_cleanup = !self.busy && self.cleanup_result.is_some();
                    egui::popup_below_widget(
                        ui,
                        export_popup_id,
                        &exp_resp,
                        egui::PopupCloseBehavior::CloseOnClickOutside,
                        |ui| {
                            ui.spacing_mut().item_spacing = Vec2::ZERO;
                            ui.set_width(176.0_f32);
                            if Self::ui_menu_item(ui, "Treemap as CSV", true).clicked() {
                                export_action = Some(ExportAction::TreemapCsv);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            if Self::ui_menu_item(ui, "Treemap as JSON", true).clicked() {
                                export_action = Some(ExportAction::TreemapJson);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            ui.add_space(4.0);
                            Self::draw_hline(ui, Color32::from_rgb(38, 38, 38));
                            ui.add_space(4.0);
                            if Self::ui_menu_item(ui, "Duplicates as CSV", has_dups).clicked() {
                                export_action = Some(ExportAction::DuplicatesCsv);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            if Self::ui_menu_item(ui, "Duplicates as JSON", has_dups).clicked() {
                                export_action = Some(ExportAction::DuplicatesJson);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            ui.add_space(4.0);
                            Self::draw_hline(ui, Color32::from_rgb(38, 38, 38));
                            ui.add_space(4.0);
                            if Self::ui_menu_item(ui, "Cleanup as CSV", has_cleanup).clicked() {
                                export_action = Some(ExportAction::CleanupCsv);
                                ui.memory_mut(|m| m.close_popup());
                            }
                            if Self::ui_menu_item(ui, "Cleanup as JSON", has_cleanup).clicked() {
                                export_action = Some(ExportAction::CleanupJson);
                                ui.memory_mut(|m| m.close_popup());
                            }
                        },
                    );

                    if self.tab == ViewTab::Duplicates {
                        if Self::ui_button(
                            ui,
                            "Find Duplicates",
                            BtnStyle::Outline,
                            !self.busy,
                            32.0,
                        )
                        .clicked()
                        {
                            self.start_duplicates();
                        }
                        self.draw_duplicate_exclusions(ui);
                        if let Some(dup) = &self.dup_report {
                            if !dup.groups.is_empty()
                                && Self::ui_button(
                                    ui,
                                    "Select Copies (Keep 1st)",
                                    BtnStyle::Ghost,
                                    !self.busy || self.duplicate_progress.is_some(),
                                    32.0,
                                )
                                .clicked()
                            {
                                self.selected_nodes.clear();
                                self.cleanup_empty_selected.clear();
                                for g in &dup.groups {
                                    for &id in g.node_ids.iter().skip(1) {
                                        self.selected_nodes.insert(id);
                                    }
                                }
                            }
                        }
                    }

                    {
                        let sel_count = self.selected_nodes.len();
                        let sel_size = self.selected_bytes();
                        let del_label = if sel_count > 0 {
                            format!("Delete Selected ({sel_count} · {})", format_bytes(sel_size))
                        } else {
                            "Delete Selected (0)".to_string()
                        };
                        if Self::ui_button(
                            ui,
                            &del_label,
                            BtnStyle::Primary,
                            !self.busy && sel_count > 0,
                            32.0,
                        )
                        .clicked()
                        {
                            self.prepare_delete_selected();
                        }

                        if sel_count > 0
                            && Self::ui_button(ui, "Clear", BtnStyle::Ghost, !self.busy || self.duplicate_progress.is_some(), 32.0)
                                .clicked()
                        {
                            self.selected_nodes.clear();
                            self.cleanup_empty_selected.clear();
                        }
                    }
                });
                if let Some(act) = export_action {
                    self.handle_export(act);
                }

                Self::draw_hline(&mut ui, Color32::from_rgb(24, 24, 24));

                // Status strip
                ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 28.0),
                    egui::Layout::right_to_left(Align::Center),
                    |ui| {
                    ui.set_min_height(28.0);
                    ui.add_space(16.0);
                    if let Some(progress) = &self.duplicate_progress {
                        if Self::ui_button(ui, "Cancel", BtnStyle::Outline, !progress.cancelled.load(Ordering::Relaxed), 22.0)
                            .on_hover_text("Cancel duplicate check").clicked()
                        {
                            progress.cancelled.store(true, Ordering::Relaxed);
                            self.busy_label = "Cancelling duplicate check...".to_string();
                        }
                    }
                    let status_job = {
                        let mono = egui::FontId::monospace(11.0_f32);
                        let mut job = egui::text::LayoutJob::default();
                        let muted = Color32::from_rgb(163, 163, 163);
                        let sep = Color32::from_rgb(82, 82, 82);
                        if self.busy && self.duplicate_progress.is_none() {
                            let text = if let Some(counters) = &self.counters {
                                if Self::ui_button(ui, "Cancel", BtnStyle::Outline, true, 22.0).clicked() {
                                    counters.request_cancel();
                                    self.busy_label = "Cancelling scan...".to_string();
                                }
                                let files = counters.files.load(Ordering::Relaxed);
                                let dirs = counters.dirs.load(Ordering::Relaxed);
                                let bytes = counters.bytes.load(Ordering::Relaxed);
                                let phase = if counters.is_cancelled() {
                                    "Cancelling scan...".to_owned()
                                } else {
                                    match counters.phase() {
                                        crate::scanner::ScanPhase::ReadingMft => {
                                            let done = counters.mft_records.load(Ordering::Relaxed);
                                            let total = counters.mft_total.load(Ordering::Relaxed);
                                            format!("Reading NTFS metadata ({}%)", done.saturating_mul(100).checked_div(total).unwrap_or(0).min(100))
                                        }
                                        crate::scanner::ScanPhase::BuildingTree => "Building file tree...".to_owned(),
                                        crate::scanner::ScanPhase::Indexing => "Indexing files and extensions...".to_owned(),
                                        crate::scanner::ScanPhase::Enumerating => "Scanning folders...".to_owned(),
                                    }
                                };
                                format!("{phase}   {files} files · {dirs} dirs · {}", format_bytes(bytes))
                            } else {
                                if let Some(cancel) = &self.cleanup_cancel {
                                    if Self::ui_button(ui, "Cancel", BtnStyle::Outline, !cancel.load(Ordering::Relaxed), 22.0).clicked() {
                                        cancel.store(true, Ordering::Relaxed);
                                        self.busy_label = "Cancelling cleanup review...".into();
                                    }
                                }
                                self.busy_label.clone()
                            };
                            job.append(&text, 0.0, egui::TextFormat::simple(mono, Color32::WHITE));
                        } else if let Some(report) = &self.report {
                            if self.cam_zoom > 1.01 {
                                let label = if self.cam_zoom >= 100.0 {
                                    format!("Reset {:.0}x", self.cam_zoom)
                                } else {
                                    format!("Reset {:.1}x", self.cam_zoom)
                                };
                                if Self::ui_button(ui, &label, BtnStyle::Ghost, true, 24.0).clicked() {
                                    self.cam_zoom = 1.0;
                                    self.cam_pan_x = 0.0;
                                    self.cam_pan_y = 0.0;
                                }
                            }
                            if self.zoom_node_id != 0 {
                                if Self::ui_button(ui, "Zoom Out", BtnStyle::Ghost, true, 24.0).clicked() {
                                    let parent = report.nodes[self.zoom_node_id as usize].parent;
                                    self.zoom_node_id = if parent == NO_PARENT { 0 } else { parent };
                                }
                                if Self::ui_button(ui, "Root", BtnStyle::Ghost, true, 24.0).clicked() {
                                    self.zoom_node_id = 0;
                                }
                            }
                            if let Some(ext) = &self.ext_filter {
                                let label = if ext.is_empty() { "Clear Highlight (no ext)".to_string() }
                                    else { format!("Clear .{ext}") };
                                let short = Self::fit_text_with_ellipsis(ui, &label,
                                    &egui::FontId::proportional(12.0), ui.available_width().min(220.0))
                                    .unwrap_or_else(|| "Clear Highlight".to_string());
                                if Self::ui_button(ui, &short, BtnStyle::Ghost, true, 24.0)
                                    .on_hover_text(label).clicked()
                                {
                                    self.ext_filter = None;
                                }
                            }
                            if let Some(progress) = &self.duplicate_progress {
                                let hash_total = progress.total_bytes.load(Ordering::Relaxed);
                                let (stage, done, total) = if hash_total > 0 {
                                    ("Hashing duplicates", progress.bytes_hashed.load(Ordering::Relaxed), hash_total)
                                } else {
                                    ("Sampling candidates", progress.bytes_sampled.load(Ordering::Relaxed),
                                        progress.total_sample_bytes.load(Ordering::Relaxed))
                                };
                                let prefix = if total == 0 || progress.cancelled.load(Ordering::Relaxed) {
                                    self.busy_label.clone()
                                } else {
                                    let done = done.min(total);
                                    format!("{stage}: {} / {} ({:.0}%)",
                                        format_bytes(done), format_bytes(total), 100.0 * done as f64 / total as f64)
                                };
                                job.append(&prefix, 0.0, egui::TextFormat::simple(mono.clone(), Color32::WHITE));
                                job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            }
                            job.append(&format!("Files: {}", report.total_files), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            job.append(&format!("Folders: {}", report.total_dirs), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            job.append(&format!("Total: {}", format_bytes(report.total_bytes)), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            if let Some(dup) = &self.dup_report {
                                job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                                job.append(&format!("Wasted: {}", format_bytes(dup.total_wasted_bytes)), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            }
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            job.append(&format!("Scan: {} ms", report.duration_ms), 0.0, egui::TextFormat::simple(mono.clone(), muted));
                            job.append("  ·  ", 0.0, egui::TextFormat::simple(mono.clone(), sep));
                            let (active_text, active_normal, target_id) = if let Some(aid) = self.active_node {
                                (
                                    format!("Selected: {} ({})", report.node_rel_path(aid),
                                        format_bytes(report.nodes[aid as usize].size)),
                                    Color32::WHITE,
                                    aid,
                                )
                            } else {
                                (
                                    format!("View: {}", report.node_rel_path(self.zoom_node_id)),
                                    Color32::from_rgb(212, 212, 212),
                                    self.zoom_node_id,
                                )
                            };
                            job.append(&active_text, 0.0, egui::TextFormat::simple(mono, system_text_color(report, target_id, active_normal)));
                        } else {
                            job.append("Idle — choose a drive or folder to start scanning.", 0.0, egui::TextFormat::simple(mono, Color32::from_rgb(115, 115, 115)));
                        }
                        job
                    };
                    ui.with_layout(egui::Layout::left_to_right(Align::Center), |ui| {
                        ui.add_space(16.0);
                        ui.add(egui::Label::new(status_job).truncate());
                    });
                });

                Self::draw_hline(&mut ui, Color32::from_rgb(24, 24, 24));

                let log_height = if self.show_log { 120.0 } else { 30.0 };
                let work_h = (ui.available_height() - log_height - ui.spacing().item_spacing.y - 1.0).max(0.0);
                let work_rect = Rect::from_min_size(
                    ui.cursor().min,
                    Vec2::new(ui.available_width(), work_h),
                );
                ui.allocate_rect(work_rect, Sense::hover());

                let mut work_ui = ui.new_child(egui::UiBuilder::new().max_rect(work_rect));
                work_ui.set_clip_rect(work_rect.intersect(inner));

                let mut pending_ctx_node: Option<(Pos2, u32)> = None;
                if self.counters.is_some() {
                    work_ui.centered_and_justified(|ui| {
                        ui.label(egui::RichText::new(&self.busy_label).size(13.0).color(Color32::from_rgb(163, 163, 163)));
                    });
                } else if self.report.is_none() {
                    let pad_top = ((work_rect.height() - 64.0_f32) * 0.5_f32).max(24.0_f32);
                    work_ui.add_space(pad_top);
                    work_ui.vertical_centered(|ui| {
                        let h_font = if self.has_serif {
                            egui::FontId::new(28.0, FontFamily::Name("EditorialSerif".into()))
                        } else {
                            egui::FontId::proportional(24.0)
                        };
                        ui.label(
                            egui::RichText::new("Drop a folder to analyze")
                                .font(h_font)
                                .color(Color32::WHITE),
                        );
                        ui.add_space(8.0);
                        ui.label(
                            egui::RichText::new("Inspect local disk usage with an interactive treemap, duplicate finder, and cleanup review.")
                                .size(12.0)
                                .color(Color32::from_rgb(163, 163, 163)),
                        );
                    });
                } else {
                    match self.tab {
                        ViewTab::Treemap if work_rect.height() < 12.0 => {}
                        ViewTab::Treemap => {
                            let left_w = (work_rect.width() * self.split_ratio)
                                .clamp(200.0, (work_rect.width() - 220.0).max(200.0));
                            let divider_x = work_rect.left() + left_w;
                            let left_rect = Rect::from_min_size(
                                work_rect.min,
                                Vec2::new(left_w, work_rect.height()),
                            );
                            let drag_rect = Rect::from_min_size(
                                Pos2::new(divider_x - 4.0, work_rect.top()),
                                Vec2::new(8.0, work_rect.height()),
                            );
                            let right_rect = Rect::from_min_max(
                                Pos2::new(divider_x + 1.0, work_rect.top()),
                                work_rect.max,
                            );

                            let drag_resp = work_ui.interact(
                                drag_rect,
                                work_ui.id().with("split_divider"),
                                Sense::drag(),
                            );
                            if drag_resp.hovered() || drag_resp.dragged() {
                                work_ui.ctx().set_cursor_icon(CursorIcon::ResizeHorizontal);
                            }
                            if drag_resp.dragged() {
                                if let Some(pos) = drag_resp.interact_pointer_pos() {
                                    let ratio = ((pos.x - work_rect.left()) / work_rect.width())
                                        .clamp(0.18, 0.78);
                                    self.split_ratio = ratio;
                                }
                            }
                            if drag_resp.drag_stopped() {
                                save_split_ratio(self.split_ratio);
                            }

                            let div_color = if drag_resp.hovered() || drag_resp.dragged() {
                                Color32::WHITE
                            } else {
                                Color32::from_rgb(38, 38, 38)
                            };
                            work_ui.painter().line_segment(
                                [
                                    Pos2::new(divider_x, work_rect.top()),
                                    Pos2::new(divider_x, work_rect.bottom()),
                                ],
                                Stroke::new(1.0_f32, div_color),
                            );

                            let mut tree_ui =
                                work_ui.new_child(egui::UiBuilder::new().max_rect(left_rect));
                            tree_ui.set_clip_rect(left_rect);

                            tree_ui.add_space(6.0_f32);
                            tree_ui.horizontal(|ui| {
                                ui.add_space(12.0_f32);
                                let width = (ui.available_width() - 12.0).max(0.0);
                                Self::search_field(ui, &mut self.search_filter, width, "Search tree & map...");
                            });
                            tree_ui.add_space(6.0_f32);
                            Self::draw_hline(&mut tree_ui, Color32::from_rgb(24, 24, 24));
                            self.refresh_search_cache(Some(ctx));
                            if !self.search_cache_query.is_empty() && self.search_pending.is_empty() {
                                tree_ui.add_space(2.0_f32);
                                tree_ui.horizontal(|ui| {
                                    ui.add_space(12.0);
                                    if Self::ui_button(ui, "Select All Matches", BtnStyle::Ghost, !self.busy && !self.search_match_ids.is_empty(), 24.0)
                                        .on_hover_text("Select matching files and folders, including folder contents").clicked()
                                    {
                                        let report = self.report.as_ref().unwrap();
                                        for &id in &self.search_match_ids {
                                            let mut parent = report.nodes[id as usize].parent;
                                            let mut covered = false;
                                            while parent != NO_PARENT {
                                                if self.search_match_ids.contains(&parent) {
                                                    covered = true;
                                                    break;
                                                }
                                                parent = report.nodes[parent as usize].parent;
                                            }
                                            if !covered {
                                                self.selected_nodes.insert(id);
                                            }
                                        }
                                    }
                                });
                            }

                            {
                                let report_ref = self.report.as_ref().unwrap();
                                let searching = !self.search_cache_query.is_empty();
                                let cap = effective_tree_row_cap();
                                let key = (self.report_gen, self.zoom_node_id, cap);
                                if !searching && self.tree_rows_key != Some(key) {
                                    self.tree_rows.clear();
                                    collect_visible_tree_rows(report_ref, &self.expanded_dirs,
                                        self.zoom_node_id, 0, cap, &mut self.tree_rows);
                                    self.tree_rows_key = Some(key);
                                }
                                let rows = if searching { &self.search_rows } else { &self.tree_rows };
                                let search_match_ids = &self.search_match_ids;
                                let search_ancestor_ids = &self.search_ancestor_ids;
                                let zoom_size =
                                    report_ref.nodes[self.zoom_node_id as usize].size.max(1);
                                let selected_nodes = &mut self.selected_nodes;
                                let expanded_dirs = &mut self.expanded_dirs;
                                let zoom_node_id = &mut self.zoom_node_id;
                                let active_node = &mut self.active_node;
                                let tree_rows_key = &mut self.tree_rows_key;
                                const ROW_HEIGHT: f32 = 26.0;
                                let mut scroll = egui::ScrollArea::vertical().id_salt("tree_scroll");
                                if let Some(nid) = self.scroll_to_node.take() {
                                    if let Some(index) = rows.iter().position(|&(id, _)| id == nid) {
                                        let pitch = ROW_HEIGHT + tree_ui.spacing().item_spacing.y;
                                        scroll = scroll.vertical_scroll_offset(
                                            (index as f32 * pitch - tree_ui.available_height() * 0.5).max(0.0),
                                        );
                                    }
                                }
                                if searching && rows.is_empty() {
                                    tree_ui.add_space(12.0);
                                    tree_ui.label(egui::RichText::new(if self.search_pending.is_empty() { "No matching files or folders." } else { "Searching…" })
                                        .size(12.0).color(Color32::from_rgb(120, 120, 120)));
                                }
                                scroll.show_rows(&mut tree_ui, ROW_HEIGHT, rows.len(), |ui, range| {
                                        for &(nid, depth) in &rows[range] {
                                            let node = &report_ref.nodes[nid as usize];
                                            let is_sel = selected_nodes.contains(&nid);
                                            let is_active = *active_node == Some(nid);
                                            let is_hit =
                                                searching && search_match_ids.contains(&nid);
                                            let pct = (node.size as f64 / zoom_size as f64) * 100.0;

                                            ui.push_id(nid, |ui| ui.horizontal(|ui| {
                                                ui.set_min_height(ROW_HEIGHT);
                                                let row_rect = Rect::from_min_size(
                                                    ui.cursor().min,
                                                    Vec2::new(ui.available_width(), ROW_HEIGHT),
                                                );
                                                if is_active {
                                                    ui.painter().rect_filled(
                                                        row_rect,
                                                        Rounding::ZERO,
                                                        Color32::from_rgb(23, 23, 23),
                                                    );
                                                } else if ui.rect_contains_pointer(row_rect) {
                                                    ui.painter().rect_filled(
                                                        row_rect,
                                                        Rounding::ZERO,
                                                        Color32::from_rgb(10, 10, 10),
                                                    );
                                                }
                                                ui.painter().line_segment(
                                                    [row_rect.left_bottom(), row_rect.right_bottom()],
                                                    Stroke::new(1.0_f32, Color32::from_rgb(16, 16, 16)),
                                                );
                                                ui.add_space((10.0 + depth as f32 * 14.0).min(ui.available_width() * 0.25));
                                                if node.parent != NO_PARENT {
                                                    let mut checked = is_sel;
                                                    if Self::ui_sharp_checkbox(ui, &mut checked, "", true).changed() {
                                                        if checked {
                                                            selected_nodes.insert(nid);
                                                        } else {
                                                            selected_nodes.remove(&nid);
                                                        }
                                                        *active_node = Some(nid);
                                                    }
                                                } else {
                                                    ui.allocate_exact_size(Vec2::new(18.0, ROW_HEIGHT), Sense::hover());
                                                }
                                                if node.is_dir {
                                                    let exp = if searching {
                                                        nid == *zoom_node_id
                                                            || search_ancestor_ids.contains(&nid)
                                                    } else {
                                                        expanded_dirs.contains(&nid)
                                                    };
                                                    let sym = if exp { "[-]" } else { "[+]" };
                                                    if ui
                                                        .add_sized(
                                                            [26.0, ROW_HEIGHT],
                                                            egui::Button::new(
                                                                egui::RichText::new(sym)
                                                                    .monospace()
                                                                    .size(11.0)
                                                                    .color(Color32::from_rgb(163, 163, 163)),
                                                            )
                                                            .frame(false),
                                                        )
                                                        .clicked()
                                                    {
                                                        *tree_rows_key = None;
                                                        if expanded_dirs.contains(&nid) {
                                                            expanded_dirs.remove(&nid);
                                                        } else {
                                                            expanded_dirs.insert(nid);
                                                        }
                                                    }
                                                } else {
                                                    ui.allocate_exact_size(Vec2::new(26.0, ROW_HEIGHT), Sense::hover());
                                                }
                                                let label_color = if protected_node_reason(report_ref, nid).is_some() {
                                                    PROTECTED_TEXT
                                                } else if is_hit || is_active {
                                                    Color32::WHITE
                                                } else if searching {
                                                    Color32::from_rgb(135, 135, 135)
                                                } else if node.is_dir {
                                                    Color32::WHITE
                                                } else {
                                                    Color32::from_rgb(212, 212, 212)
                                                };
                                                let metrics = egui::RichText::new(format!(
                                                    "{} ({pct:.1}%)", format_bytes(node.size)
                                                )).monospace().size(11.0).color(Color32::from_rgb(163, 163, 163));
                                                let name_resp = Self::label_with_trailing(ui, metrics, egui::FontId::monospace(11.0),
                                                    egui::Label::new(
                                                        egui::RichText::new(report_ref.node_name(nid))
                                                            .size(12.0)
                                                            .color(label_color),
                                                    )
                                                    .truncate()
                                                    .sense(Sense::click()),
                                                );
                                                if name_resp.double_clicked() && node.is_dir {
                                                    *zoom_node_id = nid;
                                                    expanded_dirs.insert(nid);
                                                    *tree_rows_key = None;
                                                } else if name_resp.clicked() {
                                                    *active_node = Some(nid);
                                                }
                                                if name_resp.hovered()
                                                    && ui.input(|i| i.pointer.secondary_pressed())
                                                {
                                                    let pos = ui
                                                        .input(|i| {
                                                            i.pointer
                                                                .interact_pos()
                                                                .or_else(|| i.pointer.latest_pos())
                                                        })
                                                        .unwrap_or_else(|| name_resp.rect.center());
                                                    pending_ctx_node = Some((pos, nid));
                                                }
                                            }));
                                        }
                                    },
                                );
                            }

                            let mut map_ui =
                                work_ui.new_child(egui::UiBuilder::new().max_rect(right_rect));
                            map_ui.set_clip_rect(right_rect);
                            self.draw_treemap_panel(&mut map_ui, right_rect.shrink(4.0));
                        }
                        ViewTab::Extensions => {
                            let mut switch_treemap: Option<String> = None;
                            let mut select_ext: Option<String> = None;
                            {
                                let report_ref = self.report.as_ref().unwrap();
                                let total_bytes = report_ref.total_bytes.max(1);
                                let rows = &report_ref.extensions[..report_ref.extensions.len().min(250)];
                                egui::ScrollArea::vertical().id_salt("ext_scroll").show_rows(&mut work_ui, 36.0, rows.len(), |ui, range| {
                                    for (index, st) in rows[range.clone()].iter().enumerate() {
                                        let pct = (st.total_bytes as f64 / total_bytes as f64) * 100.0;
                                        let ext_display = if st.ext.is_empty() {
                                            "(no ext)".to_string()
                                        } else {
                                            format!(".{}", st.ext)
                                        };
                                        let is_hl = self.ext_filter.as_deref() == Some(st.ext.as_ref());
                                        ui.push_id(range.start + index, |ui| ui.horizontal(|ui| {
                                            ui.set_min_height(36.0);
                                            let row_rect = Rect::from_min_size(
                                                ui.cursor().min,
                                                Vec2::new(ui.available_width(), 36.0),
                                            );
                                            if ui.rect_contains_pointer(row_rect) {
                                                ui.painter().rect_filled(
                                                    row_rect,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(10, 10, 10),
                                                );
                                            }
                                            ui.painter().line_segment(
                                                [row_rect.left_bottom(), row_rect.right_bottom()],
                                                Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                            );
                                            ui.add_space(16.0);
                                            let (sq, _) = ui.allocate_exact_size(Vec2::splat(10.0), Sense::hover());
                                            ui.painter().rect_filled(sq, Rounding::ZERO, category_color(&st.ext));
                                            ui.add_space(6.0);
                                            ui.allocate_ui_with_layout([120.0, 36.0].into(), egui::Layout::left_to_right(Align::Center), |ui| {
                                                ui.set_width(120.0);
                                                ui.add(egui::Label::new(egui::RichText::new(&ext_display)
                                                    .monospace().size(12.0).color(Color32::WHITE)).truncate())
                                                    .on_hover_text(&ext_display);
                                            });
                                            ui.label(
                                                egui::RichText::new(format!("{:<18}", st.category))
                                                    .size(11.5)
                                                    .color(Color32::from_rgb(163, 163, 163)),
                                            );
                                            ui.label(
                                                egui::RichText::new(format!(
                                                    "{:>7} files  ·  {:>10} ({pct:.1}%)",
                                                    st.file_count,
                                                    format_bytes(st.total_bytes)
                                                ))
                                                .monospace()
                                                .size(11.5)
                                                .color(Color32::from_rgb(212, 212, 212)),
                                            );
                                            ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                                                ui.add_space(16.0);
                                                if Self::ui_button(ui, "Select All", BtnStyle::Ghost, !self.busy, 26.0).clicked() {
                                                    select_ext = Some(st.ext.to_string());
                                                }
                                                let hl_lbl = if is_hl { "Highlighted" } else { "Highlight" };
                                                if Self::ui_button(
                                                    ui,
                                                    hl_lbl,
                                                    if is_hl { BtnStyle::Primary } else { BtnStyle::Ghost },
                                                    true,
                                                    26.0,
                                                )
                                                .clicked()
                                                {
                                                    switch_treemap = Some(st.ext.to_string());
                                                }
                                            });
                                        }));
                                    }
                                });
                            }
                            if let Some(ext) = switch_treemap {
                                self.ext_filter = Some(ext);
                                self.tab = ViewTab::Treemap;
                            }
                            if let Some(ext) = select_ext {
                                if let Some(report_ref) = &self.report {
                                    for &fid in &report_ref.largest_files {
                                        let node_ext = report_ref.node_ext(fid);
                                        if (ext.is_empty() && node_ext.is_empty())
                                            || (!ext.is_empty() && node_ext.eq_ignore_ascii_case(&ext))
                                        {
                                            self.selected_nodes.insert(fid);
                                        }
                                    }
                                }
                            }
                        }
                        ViewTab::LargeFiles => {
                            let mut select_listed = false;
                            {
                                let report_ref = self.report.as_ref().unwrap();
                                work_ui.add_space(6.0);
                                work_ui.horizontal(|ui| {
                                    ui.add_space(16.0);
                                    ui.label(
                                        egui::RichText::new("Filter path:")
                                            .size(12.0)
                                            .color(Color32::from_rgb(163, 163, 163)),
                                    );
                                    let width = (ui.available_width() - 130.0).clamp(120.0, 320.0);
                                    Self::search_field(
                                        ui,
                                        &mut self.search_filter,
                                        width,
                                        "Filter by folder, filename, or .ext...",
                                    );
                                    let ready = self.large_files_key.as_ref().is_some_and(|(gen, query)| *gen == self.report_gen && *query == self.search_filter.to_ascii_lowercase())
                                        && (self.large_files_rows.len() == 500 || self.large_files_cursor >= report_ref.largest_files.len());
                                    select_listed = Self::ui_button(ui, "Select All (listed)", BtnStyle::Ghost, !self.busy && ready && !self.large_files_rows.is_empty(), 30.0)
                                        .on_hover_text("Select all files in this filtered list (up to 500)").clicked();
                                });
                                work_ui.add_space(6.0);
                                Self::draw_hline(&mut work_ui, Color32::from_rgb(24, 24, 24));
                                let needle = self.search_filter.to_ascii_lowercase();
                                let key = (self.report_gen, needle);
                                if self.large_files_key.as_ref() != Some(&key) {
                                    self.large_files_key = Some(key);
                                    self.large_files_cursor = 0;
                                    self.large_files_rows.clear();
                                }
                                let needle = &self.large_files_key.as_ref().unwrap().1;
                                let deadline = std::time::Instant::now() + std::time::Duration::from_millis(3);
                                let files = &report_ref.largest_files;
                                while self.large_files_rows.len() < 500 && self.large_files_cursor < files.len() {
                                    let fid = files[self.large_files_cursor];
                                    self.large_files_cursor += 1;
                                    let node = &report_ref.nodes[fid as usize];
                                    if (node.parent != NO_PARENT || fid == 0)
                                        && (needle.is_empty() || contains_ignore_case(&report_ref.node_rel_path(fid), needle))
                                    {
                                        self.large_files_rows.push(fid);
                                    }
                                    if self.large_files_cursor % 128 == 0 && std::time::Instant::now() >= deadline {
                                        ctx.request_repaint();
                                        break;
                                    }
                                }
                                let selected_nodes = &mut self.selected_nodes;
                                let rows = &self.large_files_rows;
                                if select_listed { selected_nodes.extend(rows.iter().copied()); }
                                egui::ScrollArea::vertical().id_salt("large_scroll").show_rows(&mut work_ui, 30.0, rows.len(), |ui, range| {
                                    for &fid in &rows[range] {
                                        let node = &report_ref.nodes[fid as usize];
                                        let rel = report_ref.node_rel_path(fid);
                                        ui.push_id(fid, |ui| ui.horizontal(|ui| {
                                            ui.set_min_height(30.0);
                                            let row_rect = Rect::from_min_size(
                                                ui.cursor().min,
                                                Vec2::new(ui.available_width(), 30.0),
                                            );
                                            if ui.rect_contains_pointer(row_rect) {
                                                ui.painter().rect_filled(
                                                    row_rect,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(10, 10, 10),
                                                );
                                            }
                                            ui.painter().line_segment(
                                                [row_rect.left_bottom(), row_rect.right_bottom()],
                                                Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                            );
                                            ui.add_space(16.0);
                                            let mut checked = selected_nodes.contains(&fid);
                                            if Self::ui_sharp_checkbox(ui, &mut checked, "", true).changed() {
                                                if checked {
                                                    selected_nodes.insert(fid);
                                                } else {
                                                    selected_nodes.remove(&fid);
                                                }
                                            }
                                            ui.label(
                                                egui::RichText::new(format!("{:>10}", format_bytes(node.size)))
                                                    .monospace()
                                                    .size(12.0)
                                                    .color(Color32::WHITE),
                                            );
                                            ui.add_space(12.0);
                                            let category = egui::RichText::new(category_name(report_ref.node_ext(fid)))
                                                .size(11.5).color(Color32::from_rgb(140, 140, 140));
                                            let lbl_resp = Self::label_with_trailing(ui, category, egui::FontId::proportional(11.5),
                                                egui::Label::new(
                                                    egui::RichText::new(rel)
                                                        .monospace()
                                                        .size(12.0)
                                                        .color(system_text_color(report_ref, fid, Color32::from_rgb(212, 212, 212))),
                                                )
                                                .truncate()
                                                .sense(Sense::click()),
                                            );
                                            if lbl_resp.hovered()
                                                && ui.input(|i| i.pointer.secondary_pressed())
                                            {
                                                let pos = ui
                                                    .input(|i| {
                                                        i.pointer
                                                            .interact_pos()
                                                            .or_else(|| i.pointer.latest_pos())
                                                    })
                                                    .unwrap_or_else(|| lbl_resp.rect.center());
                                                pending_ctx_node = Some((pos, fid));
                                            }
                                        }));
                                    }
                                });
                            }
                        }
                        ViewTab::Cleanup => {
                            let mut analyze = false;
                            let previous = (self.cleanup_kind, self.cleanup_min_mb, self.cleanup_min_days);
                            work_ui.add_space(6.0);
                            work_ui.horizontal_wrapped(|ui| {
                                ui.spacing_mut().interact_size.y = 30.0;
                                ui.add_space(16.0);
                                ui.add_enabled_ui(!self.busy, |ui| {
                                    let kind_options: Vec<(CleanupKind, &'static str)> =
                                        CleanupKind::ALL
                                            .iter()
                                            .map(|&k| (k, k.label()))
                                            .collect();
                                    Self::ui_sharp_select(
                                        ui,
                                        ui.make_persistent_id("cleanup_kind_select"),
                                        &mut self.cleanup_kind,
                                        &kind_options,
                                        !self.busy,
                                    );
                                    if self.cleanup_kind != CleanupKind::EmptyFolders {
                                        ui.label(egui::RichText::new("Min MB").size(12.0).color(Color32::from_rgb(163, 163, 163)));
                                        Self::ui_number_box(ui, &mut self.cleanup_min_mb, 0..=1_048_576, !self.busy);
                                    }
                                    if self.cleanup_kind == CleanupKind::OldFiles {
                                        ui.label(egui::RichText::new("Min days").size(12.0).color(Color32::from_rgb(163, 163, 163)));
                                        Self::ui_number_box(ui, &mut self.cleanup_min_days, 1..=36500, !self.busy);
                                    }
                                    analyze = Self::ui_button(ui, "Find Candidates", BtnStyle::Outline, !self.busy, 30.0).clicked();
                                });
                            });
                            work_ui.add_space(6.0);
                            if previous != (self.cleanup_kind, self.cleanup_min_mb, self.cleanup_min_days) {
                                self.cleanup_result = None;
                            }
                            if analyze {
                                self.start_cleanup(ctx);
                            }
                            Self::draw_hline(&mut work_ui, Color32::from_rgb(24, 24, 24));
                            if let Some(result) = &self.cleanup_result {
                                let report = self.report.as_ref().unwrap();
                                work_ui.allocate_ui_with_layout(
                                    Vec2::new(work_ui.available_width(), 26.0),
                                    egui::Layout::left_to_right(Align::Center),
                                    |ui| {
                                    ui.set_min_height(26.0);
                                    ui.add_space(16.0);
                                    ui.label(egui::RichText::new(format!(
                                        "{} candidates · {} potential space · {} unreadable",
                                        result.rows.len(), format_bytes(result.bytes), result.unreadable
                                    )).monospace().size(12.0).color(Color32::from_rgb(163, 163, 163)));
                                    if Self::ui_button(ui, "Select All", BtnStyle::Ghost, !self.busy && !result.rows.is_empty(), 22.0).clicked() {
                                        for row in &result.rows {
                                            self.selected_nodes.insert(row.id);
                                            if self.cleanup_kind == CleanupKind::EmptyFolders {
                                                self.cleanup_empty_selected.insert(report.node_path(row.id));
                                            }
                                        }
                                    }
                                    if self.cleanup_gen != self.report_gen {
                                        ui.label(egui::RichText::new("Scan changed · refresh candidates").size(11.5).color(Color32::from_rgb(163, 163, 163)));
                                    }
                                });
                                let rows = &result.rows;
                                egui::ScrollArea::vertical().id_salt("cleanup_scroll").show_rows(&mut work_ui, 30.0, rows.len(), |ui, range| {
                                    for row in &rows[range] {
                                        let id = row.id;
                                        let node = &report.nodes[id as usize];
                                        ui.push_id(id, |ui| ui.horizontal(|ui| {
                                            ui.set_min_height(30.0);
                                            let row_rect = Rect::from_min_size(
                                                ui.cursor().min,
                                                Vec2::new(ui.available_width(), 30.0),
                                            );
                                            if ui.rect_contains_pointer(row_rect) {
                                                ui.painter().rect_filled(
                                                    row_rect,
                                                    Rounding::ZERO,
                                                    Color32::from_rgb(10, 10, 10),
                                                );
                                            }
                                            ui.painter().line_segment(
                                                [row_rect.left_bottom(), row_rect.right_bottom()],
                                                Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                            );
                                            ui.add_space(16.0);
                                            let mut checked = self.selected_nodes.contains(&id);
                                            if Self::ui_sharp_checkbox(ui, &mut checked, "", !self.busy).changed() {
                                                if checked {
                                                    self.selected_nodes.insert(id);
                                                    if self.cleanup_kind == CleanupKind::EmptyFolders {
                                                        self.cleanup_empty_selected.insert(report.node_path(id));
                                                    }
                                                } else {
                                                    self.selected_nodes.remove(&id);
                                                    self.cleanup_empty_selected.remove(&report.node_path(id));
                                                }
                                            }
                                            ui.label(egui::RichText::new(format!("{:>10}", format_bytes(node.size))).monospace().size(12.0).color(Color32::WHITE));
                                            ui.add_space(12.0);
                                            let response = Self::label_with_trailing(ui,
                                                egui::RichText::new(&row.reason).size(11.5).color(Color32::from_rgb(140, 140, 140)),
                                                egui::FontId::proportional(11.5),
                                                egui::Label::new(egui::RichText::new(report.node_rel_path(id)).monospace().size(12.0).color(system_text_color(report, id, Color32::from_rgb(212, 212, 212)))).truncate().sense(Sense::click()),
                                            );
                                            if response.hovered()
                                                && ui.input(|i| i.pointer.secondary_pressed())
                                            {
                                                let pos = ui
                                                    .input(|i| {
                                                        i.pointer
                                                            .interact_pos()
                                                            .or_else(|| i.pointer.latest_pos())
                                                    })
                                                    .unwrap_or_else(|| response.rect.center());
                                                pending_ctx_node = Some((pos, id));
                                            }
                                        }));
                                    }
                                });
                                if rows.is_empty() {
                                    work_ui.centered_and_justified(|ui| {
                                        ui.label(egui::RichText::new("No candidates match these filters.").size(13.0).color(Color32::from_rgb(163, 163, 163)));
                                    });
                                }
                            } else {
                                work_ui.centered_and_justified(|ui| {
                                    ui.label(egui::RichText::new(if self.cleanup_cancel.is_some() {
                                        self.busy_label.as_str()
                                    } else {
                                        "Choose a category and Find Candidates to review possible cleanup items."
                                    }).size(13.0).color(Color32::from_rgb(163, 163, 163)));
                                });
                            }
                        }
                        ViewTab::Duplicates => {
                            if let Some(dup) = &self.dup_report {
                                if dup.groups.is_empty() {
                                    work_ui.centered_and_justified(|ui| {
                                        ui.label(
                                            egui::RichText::new("No duplicate files matched the current threshold.")
                                                .size(13.0)
                                                .color(Color32::from_rgb(163, 163, 163)),
                                        );
                                    });
                                } else {
                                    let report_ref = self.report.as_ref().unwrap();
                                    let selected_nodes = &mut self.selected_nodes;
                                    let groups = &dup.groups[..dup.groups.len().min(300)];
                                    let mut group_offsets = Vec::with_capacity(groups.len() + 1);
                                    group_offsets.push(0);
                                    for group in groups {
                                        group_offsets.push(group_offsets.last().unwrap() + 1 + group.node_ids.len());
                                    }
                                    let row_count = *group_offsets.last().unwrap();
                                    egui::ScrollArea::vertical().id_salt("dup_scroll").show_rows(&mut work_ui, 26.0, row_count, |ui, range| {
                                        for row_index in range {
                                            let group_index = group_offsets.partition_point(|&offset| offset <= row_index) - 1;
                                            let g = &groups[group_index];
                                            let offset = row_index - group_offsets[group_index];
                                            if offset == 0 {
                                                ui.horizontal(|ui| {
                                                    ui.set_min_height(26.0);
                                                    let hdr_rect = Rect::from_min_size(
                                                        ui.cursor().min,
                                                        Vec2::new(ui.available_width(), 26.0),
                                                    );
                                                    if group_index > 0 {
                                                        ui.painter().line_segment(
                                                            [hdr_rect.left_top(), hdr_rect.right_top()],
                                                            Stroke::new(1.0_f32, Color32::from_rgb(23, 23, 23)),
                                                        );
                                                    }
                                                    ui.add_space(16.0);
                                                    let mono = egui::FontId::monospace(12.0_f32);
                                                    let mut job = egui::text::LayoutJob::default();
                                                    job.append(
                                                        &format!(
                                                            "{} copies x {} = {} wasted",
                                                            g.node_ids.len(),
                                                            format_bytes(g.size),
                                                            format_bytes(g.wasted_bytes)
                                                        ),
                                                        0.0,
                                                        egui::TextFormat::simple(mono.clone(), Color32::WHITE),
                                                    );
                                                    job.append(
                                                        &format!("   [sha256:{}]", g.hash_hex),
                                                        0.0,
                                                        egui::TextFormat::simple(mono, Color32::from_rgb(115, 115, 115)),
                                                    );
                                                    ui.add(egui::Label::new(job).truncate());
                                                });
                                            } else {
                                                let idx = offset - 1;
                                                let nid = g.node_ids[idx];
                                                let rel = report_ref.node_rel_path(nid);
                                                ui.push_id(nid, |ui| ui.horizontal(|ui| {
                                                    ui.set_min_height(26.0);
                                                    let row_rect = Rect::from_min_size(
                                                        ui.cursor().min,
                                                        Vec2::new(ui.available_width(), 26.0),
                                                    );
                                                    if ui.rect_contains_pointer(row_rect) {
                                                        ui.painter().rect_filled(
                                                            row_rect,
                                                            Rounding::ZERO,
                                                            Color32::from_rgb(10, 10, 10),
                                                        );
                                                    }
                                                    ui.add_space(32.0);
                                                    let mut checked = selected_nodes.contains(&nid);
                                                    if Self::ui_sharp_checkbox(ui, &mut checked, "", true).changed() {
                                                        if checked {
                                                            selected_nodes.insert(nid);
                                                        } else {
                                                            selected_nodes.remove(&nid);
                                                        }
                                                    }
                                                    let role = egui::RichText::new(if idx == 0 { "Original" } else { "Duplicate" })
                                                        .size(11.0).color(Color32::from_rgb(115, 115, 115));
                                                    let lbl_resp = Self::label_with_trailing(ui, role, egui::FontId::proportional(11.0),
                                                        egui::Label::new(
                                                            egui::RichText::new(rel)
                                                                .monospace()
                                                                .size(11.5)
                                                                .color(system_text_color(report_ref, nid, Color32::from_rgb(180, 180, 180))),
                                                        )
                                                        .truncate()
                                                        .sense(Sense::click()),
                                                    );
                                                    if lbl_resp.hovered()
                                                        && ui.input(|i| i.pointer.secondary_pressed())
                                                    {
                                                        let pos = ui
                                                            .input(|i| {
                                                                i.pointer
                                                                    .interact_pos()
                                                                    .or_else(|| i.pointer.latest_pos())
                                                            })
                                                            .unwrap_or_else(|| lbl_resp.rect.center());
                                                        pending_ctx_node = Some((pos, nid));
                                                    }
                                                }));
                                            }
                                        }
                                    });
                                }
                            } else {
                                work_ui.centered_and_justified(|ui| {
                                    ui.label(
                                        egui::RichText::new(if self.duplicate_progress.is_some() {
                                                self.busy_label.as_str()
                                            } else {
                                                "Click \"Find Duplicates\" above to check this scan."
                                            })
                                            .size(13.0)
                                            .color(Color32::from_rgb(163, 163, 163)),
                                    );
                                });
                            }
                        }
                    }
                }

                if let Some((pos, node_id)) = pending_ctx_node {
                    self.open_node_context_menu(ctx, pos, node_id);
                }
                Self::draw_hline(&mut ui, Color32::from_rgb(38, 38, 38));

                // Toggleable Summary Log footer strip
                let latest_log = self
                    .logs
                    .last()
                    .map(|s| s.as_str())
                    .unwrap_or("Summary Log");
                let footer_resp = ui.allocate_ui_with_layout(
                    Vec2::new(ui.available_width(), 26.0),
                    egui::Layout::left_to_right(Align::Center),
                    |ui| {
                        ui.set_min_height(26.0);
                        ui.add_space(16.0);
                        let msg_w = (ui.available_width() - 128.0_f32).max(0.0_f32);
                        ui.allocate_ui_with_layout(
                            Vec2::new(msg_w, 20.0_f32),
                            egui::Layout::left_to_right(Align::Center),
                            |ui| {
                                ui.add(
                                    egui::Label::new(
                                        egui::RichText::new(latest_log)
                                            .monospace()
                                            .size(11.0)
                                            .color(Color32::from_rgb(115, 115, 115)),
                                    )
                                    .truncate(),
                                );
                            },
                        );
                        ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                            ui.add_space(16.0);
                            let toggle_text = if self.show_log {
                                "Hide Log"
                            } else {
                                "Summary Log"
                            };
                            let font_id = egui::FontId::monospace(11.0_f32);
                            let text_w = ui.fonts(|f| {
                                f.layout_no_wrap(
                                    toggle_text.to_owned(),
                                    font_id.clone(),
                                    Color32::WHITE,
                                )
                                .size()
                                .x
                            });
                            let (tog_rect, tog_resp) = ui.allocate_exact_size(
                                Vec2::new(text_w + 16.0_f32, 20.0_f32),
                                Sense::click(),
                            );
                            let tog_color = if tog_resp.hovered() {
                                ui.ctx().set_cursor_icon(CursorIcon::PointingHand);
                                Color32::from_rgb(212, 212, 212)
                            } else {
                                Color32::from_rgb(115, 115, 115)
                            };
                            let galley = ui.fonts(|f| {
                                f.layout_no_wrap(toggle_text.to_owned(), font_id, tog_color)
                            });
                            ui.painter().galley(
                                Pos2::new(
                                    tog_rect.left(),
                                    tog_rect.center().y - galley.size().y * 0.5_f32,
                                ),
                                galley,
                                tog_color,
                            );
                            let chev_c = Pos2::new(tog_rect.right() - 5.0_f32, tog_rect.center().y);
                            let chev_s = Stroke::new(1.25_f32, tog_color);
                            if self.show_log {
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x - 3.5_f32, chev_c.y - 1.5_f32),
                                        Pos2::new(chev_c.x, chev_c.y + 2.0_f32),
                                    ],
                                    chev_s,
                                );
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x, chev_c.y + 2.0_f32),
                                        Pos2::new(chev_c.x + 3.5_f32, chev_c.y - 1.5_f32),
                                    ],
                                    chev_s,
                                );
                            } else {
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x - 3.5_f32, chev_c.y + 1.5_f32),
                                        Pos2::new(chev_c.x, chev_c.y - 2.0_f32),
                                    ],
                                    chev_s,
                                );
                                ui.painter().line_segment(
                                    [
                                        Pos2::new(chev_c.x, chev_c.y - 2.0_f32),
                                        Pos2::new(chev_c.x + 3.5_f32, chev_c.y + 1.5_f32),
                                    ],
                                    chev_s,
                                );
                            }
                            if tog_resp.clicked() {
                                self.show_log = !self.show_log;
                            }
                        });
                    },
                );
                let _ = footer_resp;
                if self.show_log {
                    Self::draw_hline(&mut ui, Color32::from_rgb(23, 23, 23));
                    ui.add_space(6.0);
                    let scroll_h = (ui.available_height() - 4.0).max(0.0);
                    egui::ScrollArea::vertical()
                        .id_salt("log_scroll")
                        .max_height(scroll_h)
                        .stick_to_bottom(true)
                        .show(&mut ui, |ui| {
                            ui.spacing_mut().item_spacing.y = 3.0;
                            ui.add_space(2.0);
                            for entry in &self.logs {
                                ui.horizontal(|ui| {
                                    ui.add_space(16.0);
                                    ui.label(
                                        egui::RichText::new(entry)
                                            .monospace()
                                            .size(11.0)
                                            .color(Color32::from_rgb(212, 212, 212)),
                                    );
                                });
                            }
                            ui.add_space(6.0);
                        });
                }

                if is_dragging {
                    ui.painter().rect_filled(
                        inner,
                        Rounding::ZERO,
                        Color32::from_rgba_unmultiplied(0, 0, 0, 217),
                    );
                    let drag_g = ui.fonts(|f| {
                        f.layout_no_wrap(
                            "DROP FOLDER TO SCAN".to_owned(),
                            egui::FontId::monospace(12.0_f32),
                            Color32::WHITE,
                        )
                    });
                    let pos = Pos2::new(
                        inner.center().x - drag_g.size().x * 0.5_f32,
                        inner.center().y - drag_g.size().y * 0.5_f32,
                    );
                    ui.painter().galley(pos, drag_g, Color32::WHITE);
                }
            });

        if self.pending_delete.is_none()
            && !self
                .context_menu
                .as_ref()
                .is_some_and(|s| s.just_opened)
            && ctx.input(|i| i.pointer.secondary_pressed())
        {
            if let Some(pos) = ctx.input(|i| i.pointer.interact_pos().or_else(|| i.pointer.latest_pos())) {
                let in_open_menu = self
                    .context_menu
                    .as_ref()
                    .and_then(|s| s.last_rect)
                    .is_some_and(|r| r.contains(pos));
                if !in_open_menu {
                    self.open_workspace_context_menu(ctx, pos);
                }
            }
        }
        self.render_context_menu(ctx);

        if self.pending_delete.is_some() {
            let mut confirm_items: Option<Vec<(PathBuf, u64, bool)>> = None;
            let mut cancel_modal = false;
            let mut exclude_protected = false;

            egui::Area::new(egui::Id::new("confirm_delete_backdrop"))
                .order(egui::Order::Middle)
                .fixed_pos(Pos2::ZERO)
                .show(ctx, |ui| {
                    let (rect, resp) = ui.allocate_exact_size(screen_rect.size(), Sense::click());
                    ui.painter().rect_filled(
                        rect,
                        Rounding::ZERO,
                        Color32::from_rgba_unmultiplied(0, 0, 0, 204),
                    );
                    if resp.clicked() {
                        cancel_modal = true;
                    }
                });

            egui::Window::new("confirm_delete")
                .id(egui::Id::new("confirm_delete_modal"))
                .order(egui::Order::Foreground)
                .title_bar(false)
                .collapsible(false)
                .resizable(false)
                .anchor(egui::Align2::CENTER_CENTER, Vec2::ZERO)
                .frame(
                    egui::Frame::none()
                        .fill(Color32::BLACK)
                        .stroke(Stroke::new(1.0_f32, Color32::WHITE))
                        .inner_margin(20.0),
                )
                .show(ctx, |ui| {
                    let pending = self.pending_delete.as_ref().unwrap();
                    ui.set_min_width(420.0);
                    ui.set_max_width(460.0);

                    let heading = if pending.protected_warnings.is_empty() {
                        "CONFIRM DELETION"
                    } else {
                        "SYSTEM FILE WARNING"
                    };
                    ui.label(
                        egui::RichText::new(heading)
                            .size(13.5)
                            .color(if pending.protected_warnings.is_empty() { Color32::WHITE } else { PROTECTED_TEXT })
                            .strong(),
                    );
                    ui.add_space(6.0);
                    ui.label(
                        egui::RichText::new(format!(
                            "{} item{} ({}) · {}",
                            pending.items.len(),
                            if pending.items.len() == 1 { "" } else { "s" },
                            format_bytes(pending.total_bytes),
                            if self.permanent_delete {
                                "Permanent"
                            } else {
                                "Recycle Bin"
                            }
                        ))
                        .monospace()
                        .size(12.0)
                        .color(Color32::from_rgb(212, 212, 212)),
                    );

                    if !pending.protected_warnings.is_empty() {
                        ui.add_space(12.0);
                        egui::Frame::none()
                            .fill(Color32::BLACK)
                            .stroke(Stroke::new(1.0_f32, Color32::from_rgb(38, 38, 38)))
                            .inner_margin(12.0)
                            .show(ui, |ui| {
                                ui.set_width(ui.available_width());
                                ui.label(
                                    egui::RichText::new("Protected OS directories/files detected:")
                                        .size(12.0)
                                        .color(Color32::WHITE),
                                );
                                ui.add_space(6.0);
                                for (path, reason) in pending.protected_warnings.iter().take(6) {
                                    ui.add(
                                        egui::Label::new(
                                            egui::RichText::new(format!("{path} [{reason}]"))
                                                .monospace()
                                                .size(11.0)
                                                .color(PROTECTED_TEXT),
                                        )
                                        .truncate(),
                                    );
                                }
                            });
                    }

                    ui.add_space(16.0);
                    ui.with_layout(egui::Layout::right_to_left(Align::Center), |ui| {
                        if Self::ui_button(
                            ui,
                            "Confirm Delete",
                            BtnStyle::Primary,
                            true,
                            32.0,
                        )
                        .clicked()
                        {
                            confirm_items = Some(pending.items.clone());
                        }
                        if !pending.protected_warnings.is_empty()
                            && pending.protected_warnings.len() < pending.items.len()
                            && Self::ui_button(
                                ui,
                                "Exclude System Paths",
                                BtnStyle::OutlineInvert,
                                true,
                                32.0,
                            )
                            .clicked()
                        {
                            exclude_protected = true;
                        }
                        if Self::ui_button(ui, "Cancel", BtnStyle::Outline, true, 32.0).clicked() {
                            cancel_modal = true;
                        }
                    });
                });

            if cancel_modal {
                self.pending_delete = None;
            } else if exclude_protected {
                if let Some(mut pending) = self.pending_delete.take() {
                    pending
                        .items
                        .retain(|(p, _, _)| is_protected_system_path(p).is_none());
                    pending.protected_warnings.clear();
                    pending.total_bytes = pending.items.iter().map(|(_, s, _)| *s).sum();
                    if !pending.items.is_empty() {
                        self.pending_delete = Some(pending);
                    }
                }
            } else if let Some(items) = confirm_items {
                self.pending_delete = None;
                self.execute_delete(items);
            }
        }
    }
}

#[inline]
fn lerp_color32(a: Color32, b: Color32, t: f32) -> Color32 {
    let k = t.clamp(0.0_f32, 1.0_f32);
    let r = (a.r() as f32 + (b.r() as f32 - a.r() as f32) * k).round() as u8;
    let g = (a.g() as f32 + (b.g() as f32 - a.g() as f32) * k).round() as u8;
    let bl = (a.b() as f32 + (b.b() as f32 - a.b() as f32) * k).round() as u8;
    Color32::from_rgb(r, g, bl)
}

#[inline]
fn paint_gradient_rect(
    painter: &egui::Painter,
    rect: Rect,
    top: Color32,
    mid: Color32,
    bot: Color32,
) {
    let mid_y = (rect.top() + rect.bottom()) * 0.5_f32;
    let uv = egui::epaint::WHITE_UV;
    let mut mesh = egui::Mesh::default();
    mesh.vertices = vec![
        egui::epaint::Vertex {
            pos: Pos2::new(rect.left(), rect.top()),
            uv,
            color: top,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.right(), rect.top()),
            uv,
            color: top,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.left(), mid_y),
            uv,
            color: mid,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.right(), mid_y),
            uv,
            color: mid,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.left(), rect.bottom()),
            uv,
            color: bot,
        },
        egui::epaint::Vertex {
            pos: Pos2::new(rect.right(), rect.bottom()),
            uv,
            color: bot,
        },
    ];
    mesh.indices = vec![0, 1, 3, 0, 3, 2, 2, 3, 5, 2, 5, 4];
    painter.add(egui::Shape::mesh(mesh));
}

#[cfg(test)]
mod cleanup_export_tests {
    use super::*;

    #[test]
    fn exports_cleanup_candidates_and_selection() -> Result<(), String> {
        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos();
        let root = std::env::temp_dir().join(format!("quota-cleanup-export-{stamp}"));
        std::fs::create_dir_all(&root).map_err(|err| err.to_string())?;
        let result = (|| -> Result<(), String> {
            std::fs::write(root.join("logs, test.log"), b"log").map_err(|err| err.to_string())?;
            std::fs::write(root.join("=SUM.log"), b"abc").map_err(|err| err.to_string())?;
            let report = scan_path(&root, &ScanCounters::new());
            let mut cleanup = find_cleanup_candidates(
                &report, CleanupKind::Logs, 0, 1, &AtomicBool::new(false),
            ).unwrap();
            assert_eq!(cleanup.rows.len(), 2);
            let id = cleanup.rows.iter().find(|row| report.node_name(row.id) == "logs, test.log").unwrap().id;
            cleanup.rows.iter_mut().find(|row| row.id == id).unwrap().reason = "Log, \"review\"".into();
            let selected = HashSet::from([id]);
            let csv = root.join("cleanup.csv");
            let json = root.join("cleanup.json");
            assert_eq!(write_cleanup_export(&csv, &report, &cleanup, CleanupKind::Logs, &selected, false, false)?, 2);
            assert_eq!(write_cleanup_export(&json, &report, &cleanup, CleanupKind::Logs, &selected, true, true)?, 2);
            let csv_text = std::fs::read_to_string(csv).map_err(|err| err.to_string())?;
            let json_text = std::fs::read_to_string(json).map_err(|err| err.to_string())?;
            assert!(csv_text.contains("\"logs, test.log\""));
            assert!(csv_text.contains("'=SUM.log"));
            assert!(csv_text.contains("\"Log, \"\"review\"\"\",true,false"));
            assert!(json_text.contains("\"candidate_count\": 2"));
            assert!(json_text.contains("\"potential_bytes\": 6"));
            assert!(json_text.contains("\"stale\": true"));
            assert!(json_text.contains("\"selected\":true"));
            assert!(json_text.contains("\"path\":\"=SUM.log\""));
            Ok(())
        })();
        std::fs::remove_dir_all(root).map_err(|err| err.to_string())?;
        result
    }
}
###__QUOTA_FILE_END:src/gui.rs
###__QUOTA_B64_BEGIN:assets/icon.ico
AAABAAQAEBAAAAEAIABoBAAARgAAACAgAAABACAAqBAAAK4EAAAwMAAAAQAgAKglAABWFQAAAAAAAAEAIABsCQAA/joAACgAAAAQAAAAIAAAAAEAIAAAAAAA
AAQAAAAAAAAAAAAAAAAAAAAAAAAQEBD/DAwM/wwMDP8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8QEBD/DAwM/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/DAwM/wwMDP8AAAD/AAAA/wEBAf97e3v/nZ2d/42Njf+Ghob/
hoaG/4WFhf+ampr/goKC/wAAAP8AAAD/AAAA/wwMDP8MDAz/AAAA/wEBAf8AAAD/ICAg/wkJCf8xMTH/XV1d/2ZmZv9aWlr/FhYW/wMDA/8CAgL/AAAA/wAA
AP8MDAz/DAwM/wAAAP8EBAT/AAAA/3d3d//CwsL/hYWF/0pKSv88PDz/hoaG/93d3f8wMDD/AAAA/wICAv8AAAD/DAwM/wwMDP8AAAD/BAQE/wAAAP+NjY3/
nJyc/wAAAP8CAgL/AwMD/wAAAP+0tLT/v7+//wAAAP8DAwP/AAAA/wwMDP8MDAz/AAAA/wMDA/8AAAD/ZWVl/yIiIv8AAAD/AgIC/wICAv8AAAD/wcHB/7u7
u/8AAAD/AwMD/wAAAP8MDAz/DAwM/wAAAP8AAAD/AAAA/wcHB/8CAgL/AAAA/w8PD/9MTEz/w8PD//j4+P83Nzf/AAAA/wMDA/8AAAD/DAwM/wwMDP8AAAD/
AAAA/wEBAf8AAAD/Li4u/7q6uv/p6en/1tbW/5OTk/8fHx//AAAA/wEBAf8AAAD/AAAA/wwMDP8MDAz/AAAA/wICAv8AAAD/Kioq//v7+/+ysrL/JSUl/wAA
AP8AAAD/AQEB/wICAv8AAAD/AAAA/wAAAP8MDAz/DAwM/wAAAP8EBAT/AAAA/4SEhP/l5eX/AAAA/wAAAP8GBgb/AAAA/1dXV/8eHh7/AAAA/wEBAf8AAAD/
DAwM/wwMDP8AAAD/BAQE/wAAAP9ZWVn/+Pj4/yEhIf8AAAD/AAAA/yIiIv/Pz8//GBgY/wAAAP8BAQH/AAAA/wwMDP8MDAz/AAAA/wAAAP8BAQH/AAAA/3Nz
c/+3t7f/dHR0/3V1df+ZmZn/o6Oj/xYWFv8AAAD/AQEB/wAAAP8MDAz/DAwM/wAAAP8AAAD/AAAA/wEBAf8AAAD/CQkJ/yMjI/8fHx//AwMD/wUFBf8DAwP/
AAAA/wEBAf8AAAD/DAwM/wwMDP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8AAAD/AAAA/wEBAf8CAgL/AAAA/wAAAP8AAAD/AAAA/wwMDP8QEBD/DAwM/wwM
DP8MDAz/DAwM/wwMDP8MDAz/DQ0N/w0NDf8MDAz/DAwM/wwMDP8MDAz/DAwM/wwMDP8QEBD/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACgAAAAgAAAAQAAAAAEAIAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAANDQ3/FxcX/xUVFf8VFRX/FRUV/xUV
Ff8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/
FRUV/xUVFf8XFxf/DQ0N/xcXF/8NDQ3/BQUF/wcHB/8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYG
Bv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8HBwf/BQUF/w0NDf8XFxf/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/
AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUV
Ff8VFRX/BwcH/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8HBwf/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/aWlp/5WVlf+Li4v/jY2N/42N
jf+NjY3/jY2N/42Njf+NjY3/jY2N/42Njf+NjY3/jY2N/4uLi/+VlZX/aWlp/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/
AAAA/wAAAP8AAAD/AgIC/wAAAP+bm5v/3t7e/87Ozv/Q0ND/0dHR/9PT0//U1NT/1NTU/9TU1P/U1NT/1NTU/9TU1P/R0dH/zc3N/9vb2/+ampr/AAAA/wIC
Av8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/DAwM/0tLS/8CAgL/AAAA/wUFBf8+Pj7/gICA/6SkpP+ysrL/r6+v/5aWlv9bW1v/Gxsb/wAAAP8EBAT/AgIC/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8SEhL/7e3t/0VFRf9mZmb/7e3t/+/v7/+wsLD/gYGB/3BwcP+Dg4P/x8fH////
///29vb/kZGR/woKCv8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xEREf/r6+v/
+fn5//////+MjIz/CgoK/wAAAP8BAQH/AAAA/wICAv8AAAD/QkJC//Dw8P//////sLCw/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUV
Ff8GBgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/ERER/+zs7P//////V1dX/wAAAP8DAwP/AwMD/wQEBP8EBAT/BAQE/wYGBv8AAAD/c3Nz////////////
RUVF/wAAAP8DAwP/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8ODg7//Pz8/5iYmP8AAAD/BgYG/wEB
Af8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8zMzP///////////96enr/AAAA/wQEBP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/xMTE//p6en/LCws/wAAAP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8FBQX/AAAA/zw8PP///////////3Z2dv8AAAD/BAQE/wAA
AP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/Ghoa/7Kysv8EBAT/AAAA/wAAAP8AAAD/AAAA/wICAv8EBAT/
AwMD/wEBAf8AAAD/pqam////////////QUFB/wAAAP8DAwP/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8CAgL/DAwM/wAAAP8AAAD/AgIC/wQEBP8BAQH/AAAA/wEBAf8AAAD/Hh4e/6mpqf///////////7u7u/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wMDA/8AAAD/AAAA/wEBAf8fHx//WVlZ/6mpqf/09PT/////////
///FxcX/FxcX/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8CAgL/
AAAA/ykpKf+Dg4P/ysrK//n5+f///////v7+///////V1dX/aWlp/wUFBf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYG
Bv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xEREf+goKD//Pz8////////////9PT0/7q6uv94eHj/Nzc3/wUFBf8AAAD/AgIC/wICAv8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8SEhL/z8/P////////////1dXV/2Zm
Zv8YGBj/AAAA/wEBAf8AAAD/AQEB/wQEBP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/
AAAA/wAAAP8DAwP/AAAA/5KSkv///////////5qamv8EBAT/AAAA/wAAAP8CAgL/BAQE/wMDA/8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8GBgb/2tra///////U1NT/BQUF/wAAAP8FBQX/AgIC/wAAAP8AAAD/
AAAA/wAAAP8BAQH/ioqK/xUVFf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xER
Ef/n5+f//////6Ghof8AAAD/BQUF/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/x0dHf/e3t7/FRUV/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/
FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/AgIC/9PT0///////vr6+/wAAAP8FBQX/AwMD/wEBAf8BAQH/AwMD/wcHB/8AAAD/enp6//r6
+v8ODg7/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/cHBw////////////
UFBQ/wAAAP8DAwP/AAAA/wAAAP8CAgL/AAAA/0RERP/9/f3/7u7u/xAQEP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/hoaG///////+/v7/l5eX/zU1Nf8ZGRn/Ghoa/zw8PP+jo6P//////+Li4v/m5ub/ExMT/wAAAP8BAQH/
AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8GBgb/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8AAAD/Li4u/5CQkP/b29v/6Ojo/97e
3v/b29v/3d3d/729vf9WVlb/ERER/729vf8YGBj/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wYGBv8VFRX/FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AQEB/wMDA/8AAAD/AAAA/wAAAP8ICAj/FhYW/xISEv8CAgL/AAAA/wAAAP8AAAD/DAwM/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/BgYG/xUVFf8VFRX/BgYG/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8EBAT/AQEB/wAAAP8AAAD/AAAA/wAAAP8DAwP/
BAQE/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8GBgb/FRUV/xUVFf8HBwf/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AQEB/wEBAf8BAQH/AQEB/wAAAP8AAAD/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wcHB/8VFRX/
FRUV/wYGBv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/BgYG/xUVFf8XFxf/DQ0N/wUFBf8HBwf/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/
BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BgYG/wYGBv8GBgb/BwcH/wUFBf8NDQ3/FxcX/w0NDf8XFxf/FRUV/xUV
Ff8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/FRUV/xUVFf8VFRX/
FRUV/xUVFf8VFRX/FRUV/xcXF/8NDQ3/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAoAAAAMAAAAGAAAAABACAAAAAAAAAkAAAAAAAA
AAAAAAAAAAAAAAAAAwMD/w8PD/8RERH/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQ
EP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/
EBAQ/xAQEP8QEBD/ERER/w8PD/8DAwP/Dw8P/yUlJf8XFxf/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZ
Gf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/
GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/FxcX/yUlJf8PDw//EBAQ/xgYGP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xgYGP8QEBD/EBAQ/xkZGf8AAAD/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEB
Af8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/
AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AgIC/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wMDA/8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZ
Gf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/Jycn/0JCQv89PT3/Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/
Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/Pj4+/z4+Pv8+Pj7/PT09/0JCQv8nJyf/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZ
Gf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wQEBP8AAAD/n5+f///////7+/v/////////////////////////////////
////////////////////////////////////////////////////////////////+/v7//////+fn5//AAAA/wQEBP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8AAAD/YmJi/6ioqP+bm5v/nZ2d/52dnf+dnZ3/
nZ2d/52dnf+dnZ3/nZ2d/52dnf+enp7/np6e/56env+enp7/nZ2d/52dnf+dnZ3/nZ2d/52dnf+dnZ3/m5ub/6ioqP9iYmL/AAAA/wICAv8AAAD/AAAA/wAA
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
BP8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/
AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wAAAP90dHT///////n5+f/7+/v//////8XFxf8zMzP/AAAA/wEBAf8AAAD/AwMD/wQE
BP8CAgL/AQEB/wAAAP8AAAD/AAAA/wEBAf8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/
EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xMTE//o6Oj///////v7+///////oaGh/wAAAP8AAAD/AwMD/wQE
BP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/
AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/AAAA/1JSUv//////+vr6///////a2tr/CgoK/wAA
AP8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8CAgL/AAAA/yQkJP+YmJj/CgoK/wAAAP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/3t7e///////9/f3////
//+Li4v/AAAA/wUFBf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/AAAA/1tbW//8/Pz/Dg4O/wAAAP8BAQH/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/39/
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
AP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/AQEB/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/EBAQ/xkZGf8AAAD/
AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AAAA/xkZGf8QEBD/
EBAQ/xkZGf8AAAD/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEB
Af8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/
AAAA/xkZGf8QEBD/EBAQ/xgYGP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AAAA/xgYGP8QEBD/Dw8P/yUlJf8XFxf/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZ
Gf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/
GRkZ/xkZGf8ZGRn/GRkZ/xkZGf8ZGRn/FxcX/yUlJf8PDw//AwMD/w8PD/8RERH/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQ
EP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/
EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/ERER/w8PD/8DAwP/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAiVBORw0KGgoAAAANSUhEUgAA
AQAAAAEACAAAAAB5Gfe6AAAJM0lEQVR42u2dPWLbNhTHn9sM3YRM7Sb0AhG6ZRN8gjAnEL1lM32C0CewvHUTdQLRYyeBYydTmboZ3trJ1NZM6qDIiVtAIsUH
PrDCf1IeiOeHX0AQBPEBEBQUdMo6AwB4Qx0FkT4BwHfUQVArAKAOgFqvdj8+UUfSsXbt3snXgACAOgBqBQDUAVArAKAOgFoBAHUA1AoAqAOgVgBAHQC1AgDq
AKgVAFAHQK0AgDoAagUA1AFQKwCgDoBaAQB1ANQKAKgDoFYAQB0AtQIA6gCoFQBQB0CtAIA6AGoFANQBUCsAoA6AWq/au2imEROMCQAmnk0KQGtQUOzNOFYA
8GVycz8BDIWQnBsS5O6H1kqXK0v2yE1UHQEYSSnZwas4lwBVqZSpLsjeAhjIKDpc+GcxKaFSeb7+lxfRUwDvGpV+ByGKIH/JIHIUn1sAgyTmx+aNIsiyr/eC
dBSiy8fgcFalR5cfACBW95P+AhjOdNzaicgetghG3FGYrm6BQZKwPcmlLrWGcnuTDzlIJoT5ep6lceGuAmz15s0b5HVT44eNVcuPY2Oe4WT2ZM6xGMJi99tJ
mdEB3FhLv5gM9mUc3RgZPE02fQIwvLeU/unj8HDuyXKzT9gAHDSCo1IY7VXKrx8PZ5+fS4UflFX4ACaKGe1Tfr2u56E4l2V/AUwyY/m1vKpZfACA4pek6imA
cWY056Jo5udWqF4CGOVGc/q+wX//Vo/naQ8BDHJmMsfXxzi7jqveAci4sfzz47zNZQcEUAG8i0zW7MjyA6w6IIAJYJCZrOXF8R47IIAJwPj6U0VtXK5kjwAM
U5M1rdH520cg7g8AY6j6tqXX+bQ3ABKTMW3t9qrsCYAJMxj10U+Ar4p7AiAyGTMEx6u0HwCkKwBwrfsAYMwMRt3uEbBT0gcA0mRUOL7vkPw4BSBMxhLJedoD
AMwlgEL7D0CajGhxp/4DMAqnDQSAvOonADSt8xMHACcP4K7qJYAaH4LqSvUSAD91AOKEAFSOAayq1i7cAihNRokYadnag1sA2mTkoxMHgPkiq1t7cAtAGa3R
oJmXPSo9B2COjyVuwvYQwNpMIEXrCxVnZ2dnZ9iTxRH7AVkjszfCA5CbzfIjdRG7AvBYmu3ppJGb/gKAqc2O2BnwGoBt1Iapd9Sl7AbAempJYLnHdwHm2+C0
sqVkM7wOkccA1qk1KVa+NgSo4wG3pTVJlJ4+DnEHROI9aemDl20hLoBVsieR58txXUd9BQC32b5UqfxDgD0mmJR7k6VaevZIxAawPjTTXWYPdZZN9BbAYQLA
U73wpz3EHxY/TAAgyp9mnnQMHHwXqEMAWFw+3PjAwMWHkbXM6lzGk/JpRn4vOPkytL5I6l3I4nyzuCRtE59Pm0M+aWqUifoXa5WrxktKWmpXZlffBldyWv9i
HufV/Q1NH8lVDYCGlQAAAFSuVg2zHC3XNQAAVr80XfQjp+XTYtJtk+D08/icpw0RAIsy3enz8XsAgB8B4C8X3j8Xv/4tfmiai739EPM/nQT0VbsyuwWwRcBZ
42zs7YeY/+HyydAVAIDPxa1mvHk+9jaR4K5N3JW5k1li83NuHzDdI5nVWnDfSh1Nk3u8eh1lR+RjqZ65RdDdPMG7CxYfM+M1dougy4mS6/n711Gm/ULgsCdo
U719xV6qmh61/nqPdmUmAAAAMJZSNsuh44Y7EPgNAAAGUkrRJMM0xewX0AMAABhKKXntq3WE2C3wAwAAwEjKqO61SduFuD4CgCY7DmYt1uKbAXixXmB9d/Fa
THWNK+Ml9nd2LwAAAKyufpZZdfAyqZAJeAMAAIqL17E6dJFAJuATAKj12oRMwP3rcEOtfzs0gPDTT3cIf6e78YDG+lzcasvuiluJ6nc8AJ7dAl80F3sHE6eI
I+h+AoD1Nc/2JGd4zYCnAADWF1JbE3n6/wcAUIjMmpagDZx7DADWF7E1bXoKAADmorKkSKx2EA0A7panO9k3E0t8A7AV+hdeK4EIaZgQGQDDBgCryJKQeAlA
oAOAwlLSyEsAEh8A3CqjGWlVqv81wDoFO/IRAHPxZf8xM5qljwDcbIOfnjoASxVAeeb2AoBlUabwEQBzMvXTPATEfATg6DgcZTJKPwE4WSCnWnvoDACLXISp
TUbuJQA3G7/1CQD3bl1UxwBcbv/YDwBogzV9BdCvKuACgCRfB0MMAKbofQFmMipvAfAE26NwEaY7AJBiDwsYAZT+AsD8eGcHoD0GIKao7obcZC09BgAx6iLx
yGhFmTrq7NMY6u5BscmYo7h2BoAhbpsyFj0EAAyvIYyNVt8B4E3nGhsBZDhTp11+HscikBqtGU6QTucHiBKjHbiUJqtCWj7geGdp1f7VeJQazWkjJ1QAgKnL
lh4G5iM8c6z1I86nyEwX7RqCXJisVYwVn/s5QlHZ5jaYSaM5Rls908EkKa5ujq0Eg/vYaM8wZgt3BgAg0ce9GYyUMNrbnOFIAgBYdsxWcpe28kvE0FwAUIZT
k3l+37AWDJdTZik/+rJ6jMPXvzkffQyDhenc9IfL+m3BcGY7ff0ep3uJfvr81wiXAABj8wn0NTcRsxd/M0MpvlMAX556kwdjAQ7vkjK4vLcW/wltnMUdgOWz
yYJgs7mfTSwvCYPxR3vpN5sl3iryXZnRFk4+TxOW33RSJ4mwZih1WZXP41oDAZwLbr8cAKoUb+HoyzJj1oDlS/N4scHS0d0pM4AvZUZ/DKYv/1m856lGcFtl
/MrJpjLYAP77mv54/bOosSR0r3TKL9BOrnsp7DZAWl5T38mIH+m5ynO8rv+z0FePbwGoc/sVIxnJxm61clF6dwDkgXGKsRT19w/RpXK3u9yuzK+wHNY7/aQo
AIZcCib3X1fqsiwd3fUvhQagvh4fCwAYCCZAsG+nO2oNoDWUVdnh9pIEALZaF+Dm5m4ov5fNBQABQAAQAAQAAUAAEAAEAAFAAOBKCC9D6NtGNFD7I0hPvgYE
ANQBUCsAoA6AWgEAdQDUCgCoA6AWQk8Q/UD4TnXyNSAAoA6AWgEAdQDUCgCoA6BWAEAdALUCAOoAqBUAUAdArQCAOgBqBQDUAVArAKAOgFoBAHUA1AoAqAOg
VgBAHQC1AgDqAKj1/G2w9drZnurka0AAQB1AUFBQEKX+Abl8DOP5YSWMAAAAAElFTkSuQmCC
###__QUOTA_B64_END:assets/icon.ico
###__QUOTA_B64_BEGIN:assets/icon_64.rgba
AAAA/wICAv8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQE
BP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/
BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8CAgL/AAAA/wICAv8mJib/KCgo/ycn
J/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/
Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycn
J/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8oKCj/JiYm/wICAv8EBAT/KCgo/wcHB/8CAgL/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMD
A/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8CAgL/BwcH/ygoKP8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycn
J/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/
AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wEB
Af8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/BAQE/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AwMD/wQEBP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wcHB/8ODg7/Dw8P/w0NDf8FBQX/AAAA/wAAAP8AAAD/AAAA/wAA
AP8DAwP/AQEB/wAAAP8ICAj/EBAQ/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AgIC/wAAAP8AAAD/DAwM/0VFRf+AgID/rq6u/8rKyv/e3t7/7u7u//Pz8//v7+//39/f/8fHx/+ioqL/dHR0/zc3N/8FBQX/AAAA/wMDA/8AAAD/
oqKi/+3t7f8MDAz/AAAA/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQE
BP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/wAAAP8hISH/
kJCQ/+bm5v///////v7+//7+/v/+/v7///////v7+//y8vL/9PT0//39/f///////v7+///////9/f3/2dnZ/4GBgf8VFRX/BQUF/+Xl5f/19fX/Dg4O/wAA
AP8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/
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
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMD
A/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wwMDP/a2tr/
//////z8/P///////Pz8//////+7u7v/HBwc/wAAAP8BAQH/AwMD/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wIC
Av8EBAT/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/
Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wICAv8AAAD/SUlJ///////9/f3//Pz8////
///8/Pz//////+/v7/9/f3//FhYW/wAAAP8AAAD/AAAA/wMDA/8DAwP/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP9eXl7///////7+/v/6+vr//v7+//z8/P/9/f3/
/////+/v7/+fn5//RERE/wkJCf8AAAD/AAAA/wAAAP8AAAD/AwMD/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/AAAA/0ZGRv/k5OT///////39/f/7+/v/+/v7//v7+//+/v7//v7+////
///k5OT/oqKi/15eXv8iIiL/AQEB/wAAAP8AAAD/AAAA/wMDA/8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/EhIS/42Njf/z8/P///////7+/v/9/f3/+fn5//j4+P/8/Pz///////7+/v//////
+fn5/87Ozv+QkJD/RUVF/wkJCf8AAAD/AAAA/wMDA/8BAQH/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wEBAf8AAAD/Gxsb/3x8fP/X19f///////7+/v/+/v7///////r6+v/39/f/+fn5//7+/v///////v7+////
///h4eH/iYmJ/yIiIv8AAAD/AQEB/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8BAQH/AwMD/wAAAP8AAAD/BQUF/zg4OP+BgYH/wcHB//Pz8////////v7+///////9/f3/+Pj4//n5+f/9/f3//v7+///////29vb/
k5OT/xMTE/8AAAD/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQE
BP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8BAQH/AwMD/wAAAP8AAAD/AAAA/wAAAP8YGBj/UFBQ/5KSkv/W1tb//f39///////+/v7/+/v7//v7+//7+/v//f39///////m5ub/RkZG/wAA
AP8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AgIC/wQEBP8BAQH/AAAA/wAAAP8AAAD/AwMD/zIyMv+JiYn/5OTk///////9/f3//Pz8//7+/v/6+vr//v7+//7+/v9dXV3/AAAA/wICAv8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wEBAf8DAwP/AwMD/wAAAP8AAAD/AAAA/wsLC/9qamr/5ubm///////7+/v///////z8/P/9/f3/+/v7/z4+Pv8AAAD/AgIC/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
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
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AQEB/wAAAP8AAAD/AgIC/wMDA/8AAAD/AAAA/wAAAP8AAAD/BwcH/xwcHP8vLy//Ozs7/z8/P/89PT3/MjIy/yMj
I/8NDQ3/AAAA/wAAAP8AAAD/AAAA/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wQE
BP8GBgb/BgYG/wQEBP8EBAT/BAQE/wQEBP8EBAT/BQUF/wcHB/8ICAj/BgYG/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wUFBf8ICAj/
BwcH/wUFBf8EBAT/BAQE/wQEBP8EBAT/BAQE/wICAv8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycn
J/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/
AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AgIC/wAAAP8/Pz//h4eH/3x8fP9+fn7/fn5+/35+fv9+fn7/fn5+/35+
fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/35+fv9+fn7/fn5+/3x8fP+Hh4f/
Pz8//wAAAP8CAgL/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wQEBP8AAAD/f39////////6+vr/////////////////////////////////////////////////
///////////////////////////////////////////////////////////////////////////////////////////6+vr//////39/f/8AAAD/BAQE/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8EBAT/AAAA/3V1df/7+/v/5ubm/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq
6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/6urq/+rq6v/q6ur/5ubm//v7+/91dXX/AAAA/wQEBP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8ICAj/ERER/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/
EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8QEBD/EBAQ/xAQEP8RERH/CAgI/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8BAQH/AQEB/wEB
Af8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/AQEB/wEBAf8BAQH/
AQEB/wEBAf8BAQH/AQEB/wEBAf8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQE
BP8nJyf/AwMD/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8DAwP/Jycn/wQEBP8EBAT/Jycn/wMDA/8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AwMD/ycnJ/8EBAT/BAQE/ycnJ/8DAwP/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/
AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAA
AP8AAAD/AAAA/wAAAP8AAAD/AAAA/wAAAP8AAAD/AAAA/wMDA/8nJyf/BAQE/wQEBP8oKCj/BwcH/wICAv8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMD
A/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/AwMD/wMDA/8DAwP/
AwMD/wMDA/8DAwP/AwMD/wICAv8HBwf/KCgo/wQEBP8CAgL/JiYm/ygoKP8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycn
J/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/
Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycnJ/8nJyf/Jycn/ycn
J/8nJyf/KCgo/yYmJv8CAgL/AAAA/wICAv8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/
BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQE
BP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8EBAT/BAQE/wQEBP8CAgL/
AAAA/w==
###__QUOTA_B64_END:assets/icon_64.rgba
