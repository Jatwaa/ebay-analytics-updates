# ============================
#  eBay Analytics Updater v1.0
# ============================

$InstallPath = "D:\Websites\ebay-analytics-web"
$UpdateRepo = "https://raw.githubusercontent.com/Jatwaa/ebay-analytics-updates/main"
$VersionFileUrl = "$UpdateRepo/metadata/version.json"
$TempDir = "$env:TEMP\eBayAnalyticsUpdate"

if (!(Test-Path $TempDir)) { New-Item -ItemType Directory -Force -Path $TempDir | Out-Null }

Write-Host "Checking for updates..." -ForegroundColor Cyan

try {
    $VersionInfo = Invoke-RestMethod -Uri $VersionFileUrl -UseBasicParsing
} catch {
    Write-Host "Failed to load version metadata." -ForegroundColor Red
    exit 1
}

$LocalVersionFile = "$InstallPath\version.txt"
if (!(Test-Path $LocalVersionFile)) {
    "1.0.0" | Set-Content $LocalVersionFile
}

$LocalVersion = Get-Content $LocalVersionFile

Write-Host "Installed version: $LocalVersion"
Write-Host "Latest version:    $($VersionInfo.latestVersion)"

if ($LocalVersion -eq $VersionInfo.latestVersion) {
    Write-Host "Already up to date." -ForegroundColor Green
    exit 0
}

Write-Host "Update available! Downloading..." -ForegroundColor Yellow

$ZipFile = "$TempDir\update.zip"
Invoke-WebRequest -Uri $VersionInfo.downloadUrl -OutFile $ZipFile

Write-Host "Extracting update..."
Expand-Archive -Path $ZipFile -DestinationPath $InstallPath -Force

# Restore environment file
$EnvFile = "$InstallPath\backend\.env"
$TemplateFile = "$InstallPath\backend\env.template"

if (!(Test-Path $EnvFile) -and (Test-Path $TemplateFile)) {
    Copy-Item $TemplateFile $EnvFile
}

Write-Host "Running npm install on backend..."
cd "$InstallPath\backend"
npm install --force --legacy-peer-deps

Write-Host "Running npm install on frontend..."
cd "$InstallPath\frontend"
npm install --force --legacy-peer-deps

Write-Host "Update completed successfully!" -ForegroundColor Green
$VersionInfo.latestVersion | Set-Content $LocalVersionFile
