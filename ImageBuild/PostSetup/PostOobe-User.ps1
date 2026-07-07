$ErrorActionPreference = "Stop"

$orgRoot = Join-Path $env:ProgramData "ImageBuild"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$logRoot = Join-Path $orgRoot "Logs"
$markerRoot = Join-Path $orgRoot "Markers"
$logFile = Join-Path $logRoot "PostOobe-User.log"
$userMarker = Join-Path $markerRoot ("UserSetup-{0}.marker" -f ($env:USERNAME -replace '[^A-Za-z0-9_.-]', '_'))
$runOnceName = "ImageBuild-UserSetup-Retry"

New-Item -ItemType Directory -Force -Path $logRoot, $markerRoot | Out-Null

function Write-Log {
    param([string] $Message)
    $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "[$stamp] [$env:USERNAME] $Message" | Tee-Object -FilePath $logFile -Append
}

function Set-RunOnceRetry {
    $scriptPath = $MyInvocation.MyCommand.Path
    $command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
    New-Item -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Force | Out-Null
    New-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name $runOnceName -Value $command -PropertyType String -Force | Out-Null
    Write-Log "Registered RunOnce retry."
}

function Get-WingetPath {
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }

    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction SilentlyContinue
    } catch {
        Write-Log "App Installer registration request failed: $($_.Exception.Message)"
    }

    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }

    $winget = Get-ChildItem "C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending |
        Select-Object -First 1

    if ($winget) {
        return $winget.FullName
    }

    return $null
}

function Install-LocalMsixApp {
    param(
        [Parameter(Mandatory = $true)]
        [string] $PackageFolder,

        [Parameter(Mandatory = $true)]
        [string] $PackageNamePattern
    )

    if (-not (Test-Path -LiteralPath $PackageFolder)) {
        Write-Log "Package folder not found: $PackageFolder"
        return $false
    }

    $arch = if ([Environment]::Is64BitOperatingSystem) { "X64" } else { "X86" }
    $package = Get-ChildItem -LiteralPath $PackageFolder -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like $PackageNamePattern -and $_.Name -match $arch } |
        Sort-Object Name -Descending |
        Select-Object -First 1

    $dependencyFolder = Join-Path $PackageFolder "Dependencies"
    $dependencies = @()
    if (Test-Path -LiteralPath $dependencyFolder) {
        $dependencies = Get-ChildItem -LiteralPath $dependencyFolder -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like "*_$arch.appx" -or $_.Name -like "*_$arch.msix" } |
            Sort-Object Name
    }

    if (-not $package) {
        Write-Log "No matching package found in $PackageFolder for pattern $PackageNamePattern."
        return $false
    }

    Write-Log "Installing local package $($package.FullName)."
    if ($dependencies.Count -gt 0) {
        Add-AppxPackage -Path $package.FullName -DependencyPath $dependencies.FullName
    } else {
        Add-AppxPackage -Path $package.FullName
    }

    return $true
}

function Install-WingetApp {
    param(
        [Parameter(Mandatory = $true)]
        [string] $PackageId
    )

    $wingetPath = $null
    for ($i = 1; $i -le 12; $i++) {
        $wingetPath = Get-WingetPath
        if ($wingetPath) {
            break
        }
        Write-Log "winget is not ready; retry $i."
        Start-Sleep -Seconds 10
    }

    if (-not $wingetPath) {
        Write-Log "winget was not available."
        return $false
    }

    $arguments = @(
        "install",
        "--exact",
        "--id", $PackageId,
        "--silent",
        "--accept-package-agreements",
        "--accept-source-agreements",
        "--disable-interactivity"
    )

    Write-Log "Installing $PackageId with winget."
    $process = Start-Process -FilePath $wingetPath -ArgumentList $arguments -Wait -PassThru -WindowStyle Hidden
    Write-Log "winget exit code: $($process.ExitCode)"
    return ($process.ExitCode -eq 0)
}

Write-Log "Starting user post-setup tasks."

try {
    if (Test-Path -LiteralPath $userMarker) {
        Write-Log "User setup marker already exists; exiting."
        exit 0
    }

    $localAppInstalled = Install-LocalMsixApp `
        -PackageFolder (Join-Path $scriptRoot "Installers\ExampleUserApp") `
        -PackageNamePattern "ExampleUserApp*Desktop*.msix"

    if (-not $localAppInstalled) {
        # Optional fallback. Replace with a real winget package ID or remove this block.
        # [void](Install-WingetApp -PackageId "Vendor.PackageId")
        Write-Log "No local user app was installed. Fallback is not configured."
    }

    "Completed: $(Get-Date -Format o)" | Set-Content -LiteralPath $userMarker -Encoding ASCII
    Write-Log "User post-setup tasks complete."
    exit 0
} catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Set-RunOnceRetry
    exit 1
}
