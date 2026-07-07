param(
    [Parameter(Mandatory = $true)]
    [int] $DiskNumber,

    [Parameter()]
    [ValidatePattern("^[A-Za-z]$")]
    [string] $WinPeDriveLetter = "P",

    [Parameter()]
    [ValidatePattern("^[A-Za-z]$")]
    [string] $ImageDriveLetter = "I",

    [Parameter()]
    [string] $BuildRoot = "C:\ImageBuild",

    [Parameter()]
    [switch] $Repartition
)

$ErrorActionPreference = "Stop"

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-IsAdmin)) {
    throw "Run this script from an elevated PowerShell window."
}

$adkEnv = "C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\DandISetEnv.bat"
$bootSect = "C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\BCDBoot\bootsect.exe"
$winpeRoot = Join-Path $BuildRoot "WinPE\WinPE_amd64"
$mediaRoot = Join-Path $winpeRoot "media"
$mountRoot = Join-Path $winpeRoot "mount"
$startnetSource = Join-Path $BuildRoot "Scripts\Startnet.cmd"
$usbContentRoot = Join-Path $BuildRoot "UsbContent"
$imageSource = Join-Path $BuildRoot "Images\CustomBase.wim"
$driverSource = Join-Path $BuildRoot "Drivers"
$installerSource = Join-Path $BuildRoot "Installers"
$postSetupSource = Join-Path $BuildRoot "PostSetup"

foreach ($path in @($adkEnv, $startnetSource, $usbContentRoot, $imageSource)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required path not found: $path"
    }
}

$disk = Get-Disk -Number $DiskNumber -ErrorAction Stop
if ($disk.BusType -ne "USB") {
    throw "Disk $DiskNumber is not USB. Refusing to continue."
}

Write-Host "USB disk selected:" -ForegroundColor Cyan
$disk | Select-Object Number, FriendlyName, BusType, PartitionStyle, Size | Format-List

if ($Repartition) {
    $diskpartScript = Join-Path $env:TEMP "imagebuild-winpe-usb-repartition.txt"
    @"
select disk $DiskNumber
clean
convert mbr
create partition primary size=4096
format quick fs=fat32 label="WINPE"
assign letter=$WinPeDriveLetter
active
create partition primary
format quick fs=ntfs label="Images"
assign letter=$ImageDriveLetter
exit
"@ | Set-Content -LiteralPath $diskpartScript -Encoding ASCII

    diskpart /s $diskpartScript
    if ($LASTEXITCODE -ne 0) {
        throw "DiskPart repartition failed with exit code $LASTEXITCODE"
    }
    Remove-Item -LiteralPath $diskpartScript -Force
}

$winPeDrive = "$($WinPeDriveLetter.ToUpper()):\"
$imageDrive = "$($ImageDriveLetter.ToUpper()):\"

if (-not (Test-Path -LiteralPath $winPeDrive)) {
    throw "WinPE drive $winPeDrive was not found."
}

if (-not (Test-Path -LiteralPath $imageDrive)) {
    throw "Image drive $imageDrive was not found."
}

$winPeVolume = Get-Volume -DriveLetter $WinPeDriveLetter -ErrorAction Stop
$imageVolume = Get-Volume -DriveLetter $ImageDriveLetter -ErrorAction Stop

if ($winPeVolume.FileSystem -ne "FAT32") {
    throw "$winPeDrive must be FAT32. Current filesystem: $($winPeVolume.FileSystem)"
}

if ($imageVolume.FileSystem -ne "NTFS") {
    throw "$imageDrive must be NTFS. Current filesystem: $($imageVolume.FileSystem)"
}

if (Test-Path -LiteralPath $winpeRoot) {
    $resolved = (Resolve-Path -LiteralPath $winpeRoot).Path
    $allowedRoot = (Resolve-Path -LiteralPath (Join-Path $BuildRoot "WinPE")).Path
    if (-not $resolved.StartsWith($allowedRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove outside expected WinPE folder: $resolved"
    }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}

Write-Host "Cleaning stale DISM mount state..." -ForegroundColor Cyan
dism /Cleanup-Wim | Out-Host

Write-Host "Creating WinPE working directory..." -ForegroundColor Cyan
cmd /c "call `"$adkEnv`" && copype amd64 `"$winpeRoot`""
if ($LASTEXITCODE -ne 0) {
    throw "copype failed with exit code $LASTEXITCODE"
}

Write-Host "Mounting WinPE boot.wim..." -ForegroundColor Cyan
dism /Mount-Image /ImageFile:"$mediaRoot\sources\boot.wim" /Index:1 /MountDir:"$mountRoot"
if ($LASTEXITCODE -ne 0) {
    throw "Failed to mount WinPE boot.wim"
}

try {
    Copy-Item -LiteralPath $startnetSource -Destination (Join-Path $mountRoot "Windows\System32\Startnet.cmd") -Force

    foreach ($driverClass in @("Storage", "Network", "Input", "Platform")) {
        $driverPath = Join-Path $driverSource $driverClass
        if (Test-Path -LiteralPath $driverPath) {
            Write-Host "Injecting $driverClass drivers into WinPE..." -ForegroundColor Cyan
            $driverLog = Join-Path $BuildRoot "Logs\Inject-WinPE-$driverClass.log"
            dism /Image:"$mountRoot" /Add-Driver /Driver:"$driverPath" /Recurse /LogPath:"$driverLog" | Out-Host
            if ($LASTEXITCODE -ne 0) {
                throw "$driverClass driver injection failed with exit code $LASTEXITCODE"
            }
        }
    }

    dism /Unmount-Image /MountDir:"$mountRoot" /Commit
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to commit WinPE boot.wim"
    }
} catch {
    dism /Unmount-Image /MountDir:"$mountRoot" /Discard | Out-Host
    throw
}

Write-Host "Copying WinPE media to $winPeDrive..." -ForegroundColor Cyan
robocopy $mediaRoot $winPeDrive /MIR /R:2 /W:1 /NFL /NDL /NP
if ($LASTEXITCODE -gt 7) {
    throw "Robocopy WinPE media failed with exit code $LASTEXITCODE"
}

if (Test-Path -LiteralPath $bootSect) {
    & $bootSect /nt60 "$($WinPeDriveLetter.ToUpper()):" /force /mbr | Out-Host
}

Write-Host "Staging imaging content to $imageDrive..." -ForegroundColor Cyan
$imagingDir = Join-Path $imageDrive "Imaging"
$imagesDir = Join-Path $imageDrive "Images"
$logsDir = Join-Path $imageDrive "Logs"
$postSetupDir = Join-Path $imageDrive "PostSetup"
$installersDir = Join-Path $imageDrive "Installers"
$driversDir = Join-Path $imageDrive "Drivers"

New-Item -ItemType Directory -Force -Path $imagingDir, $imagesDir, $logsDir, $postSetupDir, $installersDir, $driversDir | Out-Null

foreach ($stageRoot in @($imagingDir, $imagesDir, $postSetupDir, $installersDir, $driversDir)) {
    $resolvedStageRoot = (Resolve-Path -LiteralPath $stageRoot).Path
    if (-not $resolvedStageRoot.StartsWith($imageDrive, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to clean staging folder outside image drive: $resolvedStageRoot"
    }
    Get-ChildItem -LiteralPath $resolvedStageRoot -Force | Remove-Item -Recurse -Force
}

robocopy (Join-Path $usbContentRoot "Imaging") $imagingDir /MIR /R:2 /W:1 /NFL /NDL /NP
if ($LASTEXITCODE -gt 7) { throw "Failed to copy imaging scripts." }

Copy-Item -LiteralPath $imageSource -Destination (Join-Path $imagesDir "CustomBase.wim") -Force

if (Test-Path -LiteralPath $driverSource) {
    robocopy $driverSource $driversDir /MIR /R:2 /W:1 /NFL /NDL /NP
    if ($LASTEXITCODE -gt 7) { throw "Failed to copy drivers." }
}

if (Test-Path -LiteralPath $postSetupSource) {
    robocopy $postSetupSource $postSetupDir /MIR /R:2 /W:1 /NFL /NDL /NP
    if ($LASTEXITCODE -gt 7) { throw "Failed to copy post-setup scripts." }
}

if (Test-Path -LiteralPath $installerSource) {
    robocopy $installerSource $installersDir /E /R:2 /W:1 /NFL /NDL /NP
    if ($LASTEXITCODE -gt 7) { throw "Failed to copy installers." }
}

@"
Custom Windows WIM imaging USB

Boot partition: $winPeDrive
Image partition: $imageDrive

Boot this USB in UEFI mode on target computers.
Choose D in the WinPE menu only after confirming the target disk number.
"@ | Set-Content -LiteralPath (Join-Path $imageDrive "README-IMAGING-USB.txt") -Encoding ASCII

Write-Host ""
Write-Host "Final USB layout:" -ForegroundColor Green
Get-Partition -DiskNumber $DiskNumber | Sort-Object PartitionNumber |
    Select-Object DiskNumber, PartitionNumber, DriveLetter, Type, Size, Offset |
    Format-Table -AutoSize

Write-Host ""
Write-Host "Volumes:" -ForegroundColor Green
Get-Volume -DriveLetter $WinPeDriveLetter, $ImageDriveLetter |
    Select-Object DriveLetter, FileSystemLabel, FileSystem, SizeRemaining, Size |
    Format-Table -AutoSize

Write-Host ""
Write-Host "Custom WinPE USB is ready." -ForegroundColor Green
