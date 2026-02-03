<#
.SYNOPSIS
    Installs or updates Winget (Windows Package Manager) on Windows 11 Enterprise LTSC.

.DESCRIPTION
    This script performs the following actions:
    1. Checks if Winget is already installed.
    2. If not installed, it attempts to download and install the latest Winget appxbundle from GitHub.
    3. Handles potential prerequisites like the VCLibs dependency.
    4. Provides feedback on the installation process.
    5. Caches downloaded files to avoid re-downloading on repeated runs.

.NOTES
    - Run this script with Administrator privileges.
    - Requires internet access to download necessary files.
    - Designed for Windows 11 Enterprise LTSC, but should work on other Windows 10/11 versions.
    - In some highly restricted LTSC environments, direct installation of appxbundles might be blocked by
      group policies or security settings. Manual intervention or specific IT policies might be needed.
#>

$ErrorActionPreference = 'Stop' # Ensure script stops on errors

Write-Host "Checking for existing Winget installation..." -ForegroundColor Cyan

# Check if Winget is already installed
try {
    $wingetPath = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($wingetPath) {
        Write-Host "Winget is already installed at $($wingetPath.Source)." -ForegroundColor Green
        winget --version
        Write-Host "No action needed." -ForegroundColor Green
        exit 0
    }
}
catch {
    Write-Warning "Could not find winget.exe using Get-Command. Proceeding with installation attempt."
}

Write-Host "Winget not found. Attempting to install..." -ForegroundColor Yellow

# Define the download paths for Winget and its dependencies
# Always try to fetch the latest stable release from the official Microsoft Winget GitHub
$wingetGitHubReleasesUrl = "https://api.github.com/repos/microsoft/winget-cli/releases/latest"

try {
    $releaseInfo = Invoke-RestMethod -Uri $wingetGitHubReleasesUrl
    $wingetAsset = $releaseInfo.assets | Where-Object { $_.name -like "Microsoft.DesktopAppInstaller_*.msixbundle" -or $_.name -like "Microsoft.DesktopAppInstaller_*.appxbundle" } | Select-Object -First 1
    $vcLibAsset = $releaseInfo.assets | Where-Object { $_.name -eq "Microsoft.VCLibs.x64.14.00.appx" } | Select-Object -First 1
    $wingetDownloadUrl = $wingetAsset.browser_download_url
    $vcLibDownloadUrl = $vcLibAsset.browser_download_url
}
catch {
    Write-Error "Failed to retrieve the latest Winget release information from GitHub. Check your internet connection or the GitHub API status."
    exit 1
}

if (-not $wingetDownloadUrl) {
    Write-Error "Could not find a suitable Winget appxbundle/msixbundle download URL from GitHub."
    exit 1
}

if (-not $vcLibDownloadUrl) {
    Write-Warning "Could not find VCLibs dependency URL. Proceeding, but installation might fail if VCLibs is missing."
}

$tempDir = Join-Path $env:TEMP "WingetInstaller"
if (-not (Test-Path $tempDir)) {
    New-Item -ItemType Directory -Path $tempDir | Out-Null
}

$wingetFileName = Split-Path $wingetDownloadUrl -Leaf
$wingetFilePath = Join-Path $tempDir $wingetFileName

$vcLibFileName = $null
$vcLibFilePath = $null
if ($vcLibDownloadUrl) {
    $vcLibFileName = Split-Path $vcLibDownloadUrl -Leaf
    $vcLibFilePath = Join-Path $tempDir $vcLibFileName
}

# Download Winget only if not already downloaded
if (-not (Test-Path $wingetFilePath)) {
    Write-Host "Downloading Winget from: $wingetDownloadUrl" -ForegroundColor Cyan
    try {
        Invoke-WebRequest -Uri $wingetDownloadUrl -OutFile $wingetFilePath -UseBasicParsing -ErrorAction Stop
        Write-Host "Winget downloaded to: $wingetFilePath" -ForegroundColor Green
    }
    catch {
        Write-Error "Failed to download Winget. Error: $($_.Exception.Message)"
        exit 1
    }
} else {
    Write-Host "Winget installer already downloaded. Skipping download." -ForegroundColor Yellow
}

# Download VCLibs only if available and not already downloaded
if ($vcLibDownloadUrl) {
    if (-not (Test-Path $vcLibFilePath)) {
        Write-Host "Downloading VCLibs dependency from: $vcLibDownloadUrl" -ForegroundColor Cyan
        try {
            Invoke-WebRequest -Uri $vcLibDownloadUrl -OutFile $vcLibFilePath -UseBasicParsing -ErrorAction Stop
            Write-Host "VCLibs downloaded to: $vcLibFilePath" -ForegroundColor Green
        }
        catch {
            Write-Warning "Failed to download VCLibs. Error: $($_.Exception.Message). Attempting Winget installation anyway."
            $vcLibFilePath = $null # Clear path if download failed
        }
    } else {
        Write-Host "VCLibs dependency already downloaded. Skipping download." -ForegroundColor Yellow
    }
} else {
    Write-Warning "Could not find VCLibs dependency URL. Proceeding, but installation might fail if VCLibs is missing."
}

Write-Host "Installing Winget and dependencies..." -ForegroundColor Cyan

try {
    # Install VCLibs first if downloaded
    if ($vcLibFilePath -and (Test-Path $vcLibFilePath)) {
        Write-Host "Adding VCLibs package: $vcLibFilePath" -ForegroundColor Yellow
        Add-AppxPackage -Path $vcLibFilePath -ErrorAction Stop
        Write-Host "VCLibs package added successfully." -ForegroundColor Green
    }

    # Install Winget
    Write-Host "Adding Winget package: $wingetFilePath" -ForegroundColor Yellow
    Add-AppxPackage -Path $wingetFilePath -ErrorAction Stop
    Write-Host "Winget installed successfully!" -ForegroundColor Green

    # Verify installation
    Start-Sleep -Seconds 2 # Give it a moment to register
    $wingetPath = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($wingetPath) {
        Write-Host "Winget is now available at $($wingetPath.Source)." -ForegroundColor Green
        winget --version
    } else {
        Write-Warning "Winget.exe was not found in PATH after installation. You may need to restart PowerShell or your system."
    }
}
catch {
    Write-Error "Failed to install Winget or its dependencies. Error: $($_.Exception.Message)"
    Write-Error "Common issues include: missing prerequisites, corrupted downloads, or Group Policy restrictions."
    Write-Error "You might need to manually install the dependencies or adjust your system's policies."
    exit 1
}
finally {
    # Clean up temporary files
    Write-Host "Cleaning up temporary files..." -ForegroundColor Cyan
    try {
        Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "Temporary files removed." -ForegroundColor Green
    }
    catch {
        Write-Warning "Failed to remove temporary files. Error: $($_.Exception.Message)"
    }
}

Write-Host "Winget installation script finished." -ForegroundColor Green

# Execute the winget.ps1 script
$scriptPath = $MyInvocation.MyCommand.Path
& $scriptPath
