<# =====================================================================
 Start-Server.ps1  (WPF Dashboard Edition)
 Product Version: 1.0.0
 Launcher Engine Version: 3.0.0 — PowerShell 7 Safe

 - WPF GUI control panel for eBay Analytics Web App
 - Shows backend/frontend status, PID, ports, uptime, version
 - Clickable frontend URL
 - Automatic app update check on startup (backend/frontend)
 - Automatic launcher update check on startup (self-update)
 - "Update" button launches Update-WebApp.ps1 (web app)
 - "Update Launcher" button downloads + replaces this script from GitHub
 - "Release Notes" link opens GitHub version history
 - Logging for all actions
===================================================================== #>

$ErrorActionPreference = "Continue"

# ---------------- VERSIONING ----------------
$ProductVersion        = "1.0.0"   # User-facing Server Manager version
$LauncherVersion       = "3.0.0"   # Script engine (launcher) version
$LauncherInstallPath   = "D:\Websites\ebay-analytics-web"

# Path of this script (for launcher self-update bootstrap)
$CurrentScriptPath = $MyInvocation.MyCommand.Path

# Web app update system (backend/frontend)
$VersionCheckUrl       = "https://raw.githubusercontent.com/Jatwaa/ebay-analytics-updates/main/metadata/version.json"
$ReleaseNotesUrl       = "https://github.com/Jatwaa/ebay-analytics-updates/blob/main/metadata/version-history.json"
$UpdaterScript         = Join-Path $LauncherInstallPath "Update-WebApp.ps1"

# Launcher update metadata
$LauncherVersionUrl    = "https://raw.githubusercontent.com/Jatwaa/ebay-analytics-updates/main/metadata/launcher-version.json"
$LauncherDownloadTemp  = Join-Path $LauncherInstallPath "launcher-update-temp"

$script:LatestVersion           = $null
$script:UpdateAvailable         = $false
$script:LatestLauncherVersion   = $null
$script:LauncherUpdateAvailable = $false

# ---------------- PATH CONFIG ----------------
$RootDir     = $LauncherInstallPath
$BackendDir  = Join-Path $RootDir "backend"
$FrontendDir = Join-Path $RootDir "frontend"
$LogDir      = Join-Path $RootDir "logs"

$BackendPortDefault  = 5000
$FrontendPortDefault = 5173

if (!(Test-Path $LogDir)) {
    New-Item -ItemType Directory -Path $LogDir | Out-Null
}

# Log file for this run
$RunTimestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFile = Join-Path $LogDir "StartServer-$RunTimestamp.log"

# ---------------- LOGGING ----------------

function Write-Log {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Message
    Add-Content -Path $LogFile -Value $line
    Write-Host $line
}

Write-Log "====================================================="
Write-Log (" eBay Analytics Server Manager v{0}" -f $ProductVersion)
Write-Log (" Launcher Engine v{0}" -f $LauncherVersion)
Write-Log (" Root: {0}" -f $RootDir)
Write-Log "====================================================="

# ---------------- NODE / NPM DETECTION ----------------

$script:NodeExe = $null
$script:NpmCli  = $null

function Detect-NodeAndNpmCli {
    Write-Log "Detecting node and npm-cli.js..."

    $nodeCmd = Get-Command node -ErrorAction SilentlyContinue
    if (-not $nodeCmd) {
        Write-Log "ERROR: node not found in PATH."
        return $false
    }

    $script:NodeExe = $nodeCmd.Path
    Write-Log ("Node detected at: {0}" -f $script:NodeExe)

    $npmCmd = Get-Command npm -ErrorAction SilentlyContinue
    if (-not $npmCmd) {
        Write-Log "ERROR: npm not found in PATH."
        return $false
    }

    $candidates = @(
        "C:\Program Files\nodejs\node_modules\npm\bin\npm-cli.js",
        "C:\Program Files (x86)\nodejs\node_modules\npm\bin\npm-cli.js",
        (Join-Path (Split-Path $npmCmd.Path) "node_modules\npm\bin\npm-cli.js")
    )

    foreach ($c in $candidates) {
        if (Test-Path $c) {
            $script:NpmCli = $c
            Write-Log ("npm-cli.js detected at: {0}" -f $script:NpmCli)
            return $true
        }
    }

    Write-Log "ERROR: npm-cli.js not found."
    return $false
}

if (-not (Detect-NodeAndNpmCli)) {
    Add-Type -AssemblyName PresentationFramework
    [System.Windows.MessageBox]::Show(
        "Node.js or npm-cli.js could not be detected. Verify your Node installation.",
        "Startup Error",
        "OK",
        "Error"
    ) | Out-Null
    return
}

# ---------------- VERSION READERS ----------------

function Get-PackageVersion {
    param([string]$PackageJsonPath)

    if (!(Test-Path $PackageJsonPath)) {
        Write-Log ("Version read failed: missing {0}" -f $PackageJsonPath)
        return "unknown"
    }

    try {
        $json = Get-Content $PackageJsonPath -Raw | ConvertFrom-Json
        return $json.version
    }
    catch {
        Write-Log ("Version read error in {0}: {1}" -f $PackageJsonPath, $_.Exception.Message)
        return "unknown"
    }
}

$BackendVersion  = Get-PackageVersion (Join-Path $BackendDir "package.json")
$FrontendVersion = Get-PackageVersion (Join-Path $FrontendDir "package.json")

# ---------------- GLOBAL SERVER STATE ----------------

$script:BackendProc        = $null
$script:FrontendProc       = $null
$script:BackendStartTime   = $null
$script:FrontendStartTime  = $null
$script:FrontendPort       = $null
$script:BackendPort        = $BackendPortDefault

# ---------------- HELPERS ----------------

function Get-ProcessStatus {
    param([System.Diagnostics.Process]$Proc)
    if ($null -eq $Proc) { return "Stopped" }
    try {
        if ($Proc.HasExited) { return "Stopped" }
        return "Running"
    } catch {
        return "Unknown"
    }
}

function Get-Uptime {
    param([Nullable[datetime]]$StartTime)

    if (-not $StartTime) {
        return "-"
    }

    $dt = [datetime]$StartTime
    $span = (Get-Date) - $dt

    return "{0:00}:{1:00}:{2:00}" -f $span.Hours, $span.Minutes, $span.Seconds
}

function Detect-FrontendPort {
    $base = $FrontendPortDefault

    foreach ($p in $base..($base+15)) {
        try {
            $uri = "http://localhost:$p/"
            $resp = Invoke-WebRequest -Uri $uri -UseBasicParsing -TimeoutSec 1
            if ($resp.StatusCode -ge 200 -and $resp.StatusCode -lt 500) {
                Write-Log ("Frontend responded on port {0}" -f $p)
                return $p
            }
        } catch { }
    }

    Write-Log ("Frontend port not detected in range {0}-{1}" -f $base, $base+15)
    return $null
}

# ---------------- UPDATE CHECKS ----------------

function Check-ForUpdates {
    Write-Log "Checking for web app updates from GitHub..."

    try {
        $VersionInfo = Invoke-RestMethod -Uri $VersionCheckUrl -UseBasicParsing
        $script:LatestVersion = $VersionInfo.latestVersion

        if ($VersionInfo.latestVersion -ne $ProductVersion) {
            $script:UpdateAvailable = $true
            Write-Log ("Web app update available: v{0}" -f $VersionInfo.latestVersion)
        } else {
            $script:UpdateAvailable = $false
            Write-Log "No web app updates available."
        }
    }
    catch {
        Write-Log ("Failed to check web app updates: {0}" -f $_.Exception.Message)
        $script:UpdateAvailable = $false
    }
}

function Check-LauncherUpdate {
    Write-Log "Checking for launcher updates..."

    try {
        $info = Invoke-RestMethod -Uri $LauncherVersionUrl -UseBasicParsing
        $script:LatestLauncherVersion = $info.latestLauncherVersion

        if ($script:LatestLauncherVersion -ne $LauncherVersion) {
            $script:LauncherUpdateAvailable = $true
            Write-Log ("Launcher update available: v{0}" -f $script:LatestLauncherVersion)
        } else {
            $script:LauncherUpdateAvailable = $false
            Write-Log "No launcher updates available."
        }
    }
    catch {
        Write-Log ("Failed to check launcher update: {0}" -f $_.Exception.Message)
        $script:LauncherUpdateAvailable = $false
    }
}

# ---------------- START FUNCTIONS ----------------

function Start-Backend {

    if ($script:BackendProc -and -not $script:BackendProc.HasExited) {
        Write-Log ("Backend already running (PID {0})" -f $script:BackendProc.Id)
        return
    }

    Write-Log ("Starting backend in {0}" -f $BackendDir)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:NodeExe
    $psi.WorkingDirectory = $BackendDir
    $psi.Arguments = "server.js"
    $psi.CreateNoWindow = $true
    $psi.UseShellExecute = $false

    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $p.Start() | Out-Null

    $script:BackendProc = $p
    $script:BackendStartTime = Get-Date

    Write-Log ("Backend started (PID {0})" -f $p.Id)
}

function Start-Frontend {

    if ($script:FrontendProc -and -not $script:FrontendProc.HasExited) {
        Write-Log ("Frontend already running (PID {0})" -f $script:FrontendProc.Id)
        return
    }

    Write-Log ("Starting frontend in {0}" -f $FrontendDir)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:NodeExe
    $psi.WorkingDirectory = $FrontendDir
    $psi.Arguments = "`"$($script:NpmCli)`" run dev"
    $psi.CreateNoWindow = $true
    $psi.UseShellExecute = $false

    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    $p.Start() | Out-Null

    $script:FrontendProc = $p
    $script:FrontendStartTime = Get-Date

    Write-Log ("Frontend started (PID {0})" -f $p.Id)

    $script:FrontendPort = Detect-FrontendPort
}

# ---------------- STOP FUNCTIONS ----------------

function Stop-Backend {

    if ($script:BackendProc -and -not $script:BackendProc.HasExited) {
        $serverPid = $script:BackendProc.Id
        $uptime = Get-Uptime $script:BackendStartTime

        Write-Log ("Stopping backend PID {0} (uptime {1})" -f $serverPid, $uptime)

        try {
            $script:BackendProc.Kill()
            $script:BackendProc.WaitForExit()
            Write-Log ("Backend PID {0} stopped (total uptime {1})" -f $serverPid, $uptime)
        }
        catch {
            Write-Log ("Error stopping backend PID {0}: {1}" -f $serverPid, $_.Exception.Message)
        }
    }

    $script:BackendProc = $null
    $script:BackendStartTime = $null
}

function Stop-Frontend {

    if ($script:FrontendProc -and -not $script:FrontendProc.HasExited) {
        $serverPid = $script:FrontendProc.Id
        $uptime = Get-Uptime $script:FrontendStartTime

        Write-Log ("Stopping frontend PID {0} (uptime {1})" -f $serverPid, $uptime)

        try {
            $script:FrontendProc.Kill()
            $script:FrontendProc.WaitForExit()
            Write-Log ("Frontend PID {0} stopped (total uptime {1})" -f $serverPid, $uptime)
        }
        catch {
            Write-Log ("Error stopping frontend PID {0}: {1}" -f $serverPid, $_.Exception.Message)
        }
    }

    $script:FrontendProc = $null
    $script:FrontendStartTime = $null
    $script:FrontendPort = $null
}

function Stop-AllServers {
    Write-Log "Stop-AllServers invoked."
    Stop-Backend
    Stop-Frontend
}

# ---------------- WPF UI ----------------

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="eBay Analytics Server Dashboard"
        Height="440" Width="580"
        WindowStartupLocation="CenterScreen"
        ResizeMode="NoResize">

  <Grid Margin="10">

    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <StackPanel Grid.Row="0" Margin="0,0,0,10">
      <TextBlock Text="eBay Analytics Server Dashboard"
                 FontSize="18" FontWeight="Bold"/>
      <TextBlock x:Name="ProductVersionText"
                 FontSize="12" Foreground="Gray"/>
      <TextBlock x:Name="LauncherVersionText"
                 FontSize="12" Foreground="Gray"/>
      <TextBlock x:Name="UpdateNoticeText"
                 FontSize="12" Foreground="OrangeRed"/>
      <TextBlock FontSize="12">
        <Hyperlink x:Name="ReleaseNotesLink" NavigateUri="">
          <Run Text="View Release Notes"/>
        </Hyperlink>
      </TextBlock>
    </StackPanel>

    <Grid Grid.Row="1">

      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="10"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="10"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- Backend -->
      <GroupBox Header="Backend (API)" Grid.Row="0">
        <Grid Margin="5">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="80"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>

          <TextBlock Text="Status:" Grid.Row="0" Grid.Column="0"/>
          <TextBlock x:Name="BackendStatusText" Grid.Row="0" Grid.Column="1" FontWeight="Bold"/>

          <TextBlock Text="PID:" Grid.Row="1" Grid.Column="0"/>
          <TextBlock x:Name="BackendPidText" Grid.Row="1" Grid.Column="1"/>

          <TextBlock Text="Port:" Grid.Row="2" Grid.Column="0"/>
          <TextBlock x:Name="BackendPortText" Grid.Row="2" Grid.Column="1"/>

          <TextBlock Text="Version:" Grid.Row="3" Grid.Column="0"/>
          <TextBlock x:Name="BackendVersionText" Grid.Row="3" Grid.Column="1"/>
        </Grid>
      </GroupBox>

      <!-- Frontend -->
      <GroupBox Header="Frontend (React/Vite)" Grid.Row="2">
        <Grid Margin="5">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="80"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>

          <TextBlock Text="Status:" Grid.Row="0" Grid.Column="0"/>
          <TextBlock x:Name="FrontendStatusText" Grid.Row="0" Grid.Column="1" FontWeight="Bold"/>

          <TextBlock Text="PID:" Grid.Row="1" Grid.Column="0"/>
          <TextBlock x:Name="FrontendPidText" Grid.Row="1" Grid.Column="1"/>

          <TextBlock Text="Port:" Grid.Row="2" Grid.Column="0"/>
          <TextBlock x:Name="FrontendPortText" Grid.Row="2" Grid.Column="1"/>

          <TextBlock Text="URL:" Grid.Row="3" Grid.Column="0"/>
          <TextBlock Grid.Row="3" Grid.Column="1">
            <Hyperlink x:Name="FrontendLink" NavigateUri="">
              <Run Text="(not available)"/>
            </Hyperlink>
          </TextBlock>

          <TextBlock Text="Version:" Grid.Row="4" Grid.Column="0"/>
          <TextBlock x:Name="FrontendVersionText" Grid.Row="4" Grid.Column="1"/>

        </Grid>
      </GroupBox>

      <!-- Uptime -->
      <GroupBox Header="Uptime" Grid.Row="4">
        <Grid Margin="5">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="80"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <TextBlock Text="Backend:" Grid.Row="0" Grid.Column="0"/>
          <TextBlock x:Name="BackendUptimeText" Grid.Row="0" Grid.Column="1"/>

          <TextBlock Text="Frontend:" Grid.Row="1" Grid.Column="0"/>
          <TextBlock x:Name="FrontendUptimeText" Grid.Row="1" Grid.Column="1"/>

        </Grid>
      </GroupBox>

    </Grid>

    <!-- Buttons -->
    <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
      <Button x:Name="StartButton" Content="Start Servers" Width="100" Margin="5"/>
      <Button x:Name="StopButton" Content="Stop Servers" Width="100" Margin="5"/>
      <Button x:Name="RefreshButton" Content="Refresh" Width="80" Margin="5"/>
      <Button x:Name="UpdateButton" Content="Update App" Width="90" Margin="5"/>
      <Button x:Name="UpdateLauncherButton" Content="Update Launcher" Width="120" Margin="5"/>
      <Button x:Name="ExitButton" Content="Exit" Width="60" Margin="5"/>
    </StackPanel>

  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

# ---------------- UI ELEMENT CONNECTIONS ----------------

$ProductVersionText     = $window.FindName("ProductVersionText")
$LauncherVersionText    = $window.FindName("LauncherVersionText")
$UpdateNoticeText       = $window.FindName("UpdateNoticeText")
$ReleaseNotesLink       = $window.FindName("ReleaseNotesLink")

$BackendStatusText      = $window.FindName("BackendStatusText")
$BackendPidText         = $window.FindName("BackendPidText")
$BackendPortText        = $window.FindName("BackendPortText")
$BackendVersionText     = $window.FindName("BackendVersionText")

$FrontendStatusText     = $window.FindName("FrontendStatusText")
$FrontendPidText        = $window.FindName("FrontendPidText")
$FrontendPortText       = $window.FindName("FrontendPortText")
$FrontendLink           = $window.FindName("FrontendLink")
$FrontendVersionText    = $window.FindName("FrontendVersionText")

$BackendUptimeText      = $window.FindName("BackendUptimeText")
$FrontendUptimeText     = $window.FindName("FrontendUptimeText")

$StartButton            = $window.FindName("StartButton")
$StopButton             = $window.FindName("StopButton")
$RefreshButton          = $window.FindName("RefreshButton")
$UpdateButton           = $window.FindName("UpdateButton")
$UpdateLauncherButton   = $window.FindName("UpdateLauncherButton")
$ExitButton             = $window.FindName("ExitButton")

# Put version info in UI
$ProductVersionText.Text  = "Server Manager v$ProductVersion"
$LauncherVersionText.Text = "Launcher Engine v$LauncherVersion"
$BackendVersionText.Text  = $BackendVersion
$FrontendVersionText.Text = $FrontendVersion

# Release notes link
$ReleaseNotesLink.NavigateUri = $ReleaseNotesUrl
$ReleaseNotesLink.Inlines.Clear()
$ReleaseNotesLink.Inlines.Add("View Release Notes")

# ---------------- UI UPDATE FUNCTIONS ----------------

function Update-UIStatus {

    # Backend
    $BackendStatusText.Text = Get-ProcessStatus $script:BackendProc

    if ($script:BackendProc -and -not $script:BackendProc.HasExited) {
        $BackendPidText.Text = $script:BackendProc.Id
    } else {
        $BackendPidText.Text = "-"
    }

    $BackendPortText.Text = $script:BackendPort

    # Frontend
    $FrontendStatusText.Text = Get-ProcessStatus $script:FrontendProc

    if ($script:FrontendProc -and -not $script:FrontendProc.HasExited) {
        $FrontendPidText.Text = $script:FrontendProc.Id
    } else {
        $FrontendPidText.Text = "-"
    }

    if ($script:FrontendPort) {
        $url = "http://localhost:$($script:FrontendPort)/"
        $FrontendPortText.Text = $script:FrontendPort
        $FrontendLink.NavigateUri = $url
        $FrontendLink.Inlines.Clear()
        $FrontendLink.Inlines.Add($url)
    } else {
        $FrontendPortText.Text = "-"
        $FrontendLink.NavigateUri = ""
        $FrontendLink.Inlines.Clear()
        $FrontendLink.Inlines.Add("(not available)")
    }

    # Uptime text
    $BackendUptimeText.Text  = Get-Uptime $script:BackendStartTime
    $FrontendUptimeText.Text = Get-Uptime $script:FrontendStartTime

    # Update banner + buttons
    $notice = ""

    if ($script:LauncherUpdateAvailable) {
        $notice = "Launcher update available: v$($script:LatestLauncherVersion)"
        $UpdateLauncherButton.Visibility = "Visible"
    } else {
        $UpdateLauncherButton.Visibility = "Collapsed"
    }

    if ($script:UpdateAvailable -and -not $script:LauncherUpdateAvailable) {
        $notice = "Web app update available: v$($script:LatestVersion)"
    }

    $UpdateNoticeText.Text = $notice

    if ($script:UpdateAvailable) {
        $UpdateButton.Visibility = "Visible"
    } else {
        $UpdateButton.Visibility = "Collapsed"
    }
}

# Initial update checks
Check-ForUpdates
Check-LauncherUpdate

# Timer for uptime refresh
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(1)
$timer.Add_Tick({ Update-UIStatus })
$timer.Start()

# ---------------- BUTTON EVENTS ----------------

$StartButton.Add_Click({
    Write-Log "StartButton clicked."
    Start-Backend
    Start-Frontend
    Update-UIStatus
})

$StopButton.Add_Click({
    Write-Log "StopButton clicked."
    Stop-AllServers
    Update-UIStatus
})

$RefreshButton.Add_Click({
    Write-Log "RefreshButton clicked."
    if ($script:FrontendProc -and -not $script:FrontendProc.HasExited -and -not $script:FrontendPort) {
        $script:FrontendPort = Detect-FrontendPort
    }
    Update-UIStatus
})

$UpdateButton.Add_Click({
    Write-Log "UpdateButton (web app) clicked; launching updater script."
    if (Test-Path $UpdaterScript) {
        Start-Process powershell.exe -ArgumentList "-ExecutionPolicy Bypass -File `"$UpdaterScript`""
        [System.Windows.MessageBox]::Show(
            "Web app update started in a separate window. Monitor the console for progress.",
            "Update Started",
            "OK",
            "Info"
        ) | Out-Null
    } else {
        [System.Windows.MessageBox]::Show(
            "Updater script not found at:`n$UpdaterScript",
            "Updater Missing",
            "OK",
            "Error"
        ) | Out-Null
        Write-Log ("Updater script not found at: {0}" -f $UpdaterScript)
    }
})

$UpdateLauncherButton.Add_Click({
    Write-Log "Launcher update triggered."

    if (!(Test-Path $LauncherDownloadTemp)) {
        New-Item -ItemType Directory -Path $LauncherDownloadTemp | Out-Null
    }

    try {
        $meta = Invoke-RestMethod -Uri $LauncherVersionUrl -UseBasicParsing
        $zipUrl = $meta.downloadUrl

        $zipPath = Join-Path $LauncherDownloadTemp "launcher-update.zip"
        Write-Log ("Downloading launcher update from {0}" -f $zipUrl)
        Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath

        Write-Log "Extracting launcher update..."
        Expand-Archive -Path $zipPath -DestinationPath $LauncherDownloadTemp -Force

        Write-Log "Creating launcher bootstrap script..."

        $Bootstrap = @"
Start-Sleep -Seconds 2
Write-Host 'Updating launcher...'

Copy-Item '$LauncherDownloadTemp\Start-Server.ps1' '$CurrentScriptPath' -Force

Remove-Item -Recurse -Force '$LauncherDownloadTemp'

Start-Process powershell.exe -ArgumentList '-ExecutionPolicy Bypass -File ""$CurrentScriptPath""'

exit
"@

        $BootstrapPath = Join-Path $RootDir "Launcher-Bootstrap.ps1"
        $Bootstrap | Set-Content $BootstrapPath

        Write-Log ("Launcher update staged via {0}. Closing current launcher..." -f $BootstrapPath)

        Start-Process powershell.exe -ArgumentList "-ExecutionPolicy Bypass -File `"$BootstrapPath`""

        $window.Close()
    }
    catch {
        Write-Log ("Launcher update failed: {0}" -f $_.Exception.Message)
        [System.Windows.MessageBox]::Show(
            "Launcher update failed.`nCheck logs for details.",
            "Launcher Update Error",
            "OK",
            "Error"
        ) | Out-Null
    }
})

$ExitButton.Add_Click({
    Write-Log "ExitButton clicked; stopping all servers."
    Stop-AllServers
    $window.Close()
})

$FrontendLink.Add_Click({
    if ($script:FrontendPort) {
        $url = "http://localhost:$($script:FrontendPort)/"
        Write-Log ("Opening frontend browser: {0}" -f $url)
        Start-Process $url
    }
})

$ReleaseNotesLink.Add_Click({
    Write-Log ("Opening release notes: {0}" -f $ReleaseNotesUrl)
    Start-Process $ReleaseNotesUrl
})

$window.Add_Closing({
    Write-Log "Window closing; stopping all servers."
    Stop-AllServers
})

# ---------------- START GUI ----------------

Update-UIStatus
[void]$window.ShowDialog()

Write-Log "Launcher session ended."
