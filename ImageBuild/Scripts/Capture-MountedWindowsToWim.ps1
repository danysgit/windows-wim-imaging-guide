param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern("^[A-Za-z]:\\$")]
    [string] $CaptureDir,

    [Parameter()]
    [string] $ImageRoot = "C:\ImageBuild\Images",

    [Parameter()]
    [string] $ImageName = "CustomBase.wim",

    [Parameter()]
    [string] $ImageDisplayName = "CustomBase",

    [Parameter()]
    [string] $Description = "Generalized Windows reference image"
)

$ErrorActionPreference = "Stop"

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Step {
    param([string] $Message)
    $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$stamp] $Message"
}

if (-not (Test-IsAdmin)) {
    throw "Run this script from an elevated PowerShell window."
}

if (-not (Test-Path -LiteralPath $CaptureDir)) {
    throw "CaptureDir does not exist: $CaptureDir"
}

if (-not (Test-Path -LiteralPath (Join-Path $CaptureDir "Windows"))) {
    throw "CaptureDir does not look like a Windows partition: $CaptureDir"
}

$sysprepTag = Join-Path $CaptureDir "Windows\System32\Sysprep\Sysprep_succeeded.tag"
if (-not (Test-Path -LiteralPath $sysprepTag)) {
    throw "Sysprep success tag not found. Do not capture until Sysprep has completed successfully."
}

New-Item -ItemType Directory -Force -Path $ImageRoot | Out-Null

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$logRoot = Join-Path $ImageRoot "Logs\Capture-$timestamp"
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null

$transcript = Join-Path $logRoot "Capture-MountedWindowsToWim.log"
Start-Transcript -Path $transcript -Force | Out-Null

try {
    Write-Step "Capture starting."
    Write-Step "CaptureDir=$CaptureDir"
    Write-Step "ImageRoot=$ImageRoot"
    Write-Step "ImageName=$ImageName"

    $panther = Join-Path $CaptureDir "Windows\System32\Sysprep\Panther"
    if (Test-Path -LiteralPath $panther) {
        Copy-Item -LiteralPath $panther -Destination (Join-Path $logRoot "Sysprep-Panther") -Recurse -Force -ErrorAction SilentlyContinue
    }

    $configFile = Join-Path $logRoot "WimScript.ini"
    @"
[ExclusionList]
\`$ntfs.log
\hiberfil.sys
\pagefile.sys
\swapfile.sys
\System Volume Information
\Recycler
\`$Recycle.Bin
\Windows.old
\Windows\Temp\*
\Temp\*

[CompressionExclusionList]
*.mp3
*.zip
*.cab
\WINDOWS\inf\*.pnf
"@ | Set-Content -LiteralPath $configFile -Encoding ASCII

    $imageFile = Join-Path $ImageRoot $ImageName
    if (Test-Path -LiteralPath $imageFile) {
        $backup = Join-Path $ImageRoot ("{0}.old-{1}" -f $ImageName, $timestamp)
        Write-Step "Existing WIM found; moving to $backup"
        Move-Item -LiteralPath $imageFile -Destination $backup -Force
    }

    $dismLog = Join-Path $logRoot "DISM-Capture.log"
    $fullDescription = "$Description captured $timestamp"

    $args = @(
        "/Capture-Image",
        "/ImageFile:$imageFile",
        "/CaptureDir:$CaptureDir",
        "/Name:$ImageDisplayName",
        "/Description:$fullDescription",
        "/Compress:Max",
        "/CheckIntegrity",
        "/Verify",
        "/ConfigFile:$configFile",
        "/LogPath:$dismLog"
    )

    Write-Step "Running DISM capture."
    & dism.exe @args
    if ($LASTEXITCODE -ne 0) {
        throw "DISM capture failed with exit code $LASTEXITCODE"
    }

    $wimInfoLog = Join-Path $logRoot "DISM-Get-WimInfo.log"
    & dism.exe /Get-WimInfo /WimFile:$imageFile /LogPath:$wimInfoLog
    if ($LASTEXITCODE -ne 0) {
        throw "DISM Get-WimInfo failed with exit code $LASTEXITCODE"
    }

    $hash = Get-FileHash -LiteralPath $imageFile -Algorithm SHA256
    $item = Get-Item -LiteralPath $imageFile

    @"
Image ready.
Captured: $(Get-Date -Format "yyyy-MM-dd HH:mm:ss")
Source: $CaptureDir
Image: $imageFile
SizeBytes: $($item.Length)
SHA256: $($hash.Hash)
Logs: $logRoot
"@ | Set-Content -LiteralPath (Join-Path $ImageRoot "CustomBase_wim_READY.txt") -Encoding ASCII

    Write-Step "Capture complete: $imageFile"
    Write-Step ("Size: {0:N2} GB" -f ($item.Length / 1GB))
    Write-Step "SHA256: $($hash.Hash)"
    Write-Step "Logs: $logRoot"
}
finally {
    Stop-Transcript | Out-Null
}
