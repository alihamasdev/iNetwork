param(
    [string]$Version = "1.0.0",
    [string]$NumericVersion = "1.0.0.0",
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$WinDir = Split-Path -Parent $PSScriptRoot

Write-Host "Publishing iNetwork $Version ($NumericVersion) (Release, win-x64, framework-dependent)..."
dotnet publish "$WinDir\iNetwork.csproj" `
    -c Release `
    -p:Platform=x64 `
    -r win-x64 `
    --no-self-contained `
    -p:Version="$Version" `
    -p:FileVersion="$NumericVersion" `
    -p:AssemblyVersion="$NumericVersion"

if ($SkipInstaller) {
    Write-Host "Publish complete (installer skipped)."
    exit 0
}

$isccCandidates = @(
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
)
$iscc = $isccCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $iscc) {
    Write-Error "Inno Setup 6 (ISCC.exe) not found. Install it via: winget install JRSoftware.InnoSetup"
    exit 1
}

Write-Host "Compiling installer with $iscc..."
& $iscc "/DMyAppVersion=$Version" "/DMyNumericVersion=$NumericVersion" "$WinDir\installer\inetwork-setup.iss"
Write-Host "Installer created under $WinDir\dist\"
