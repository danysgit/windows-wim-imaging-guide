$ErrorActionPreference = "Stop"

$orgRoot = Join-Path $env:ProgramData "ImageBuild"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$logRoot = Join-Path $orgRoot "Logs"
$markerRoot = Join-Path $orgRoot "Markers"
$configRoot = Join-Path $scriptRoot "Config"
$logFile = Join-Path $logRoot "PostOobe-System.log"
$taskName = "ImageBuild\PostSetup-System"

New-Item -ItemType Directory -Force -Path $logRoot, $markerRoot | Out-Null

function Write-Log {
    param([string] $Message)
    $stamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "[$stamp] $Message" | Tee-Object -FilePath $logFile -Append
}

function Wait-ForNetwork {
    param(
        [string] $TestHost = "www.microsoft.com",
        [int] $Port = 443,
        [int] $Attempts = 30,
        [int] $DelaySeconds = 10
    )

    for ($i = 1; $i -le $Attempts; $i++) {
        try {
            Write-Log "Network check $i of $Attempts to ${TestHost}:$Port."
            if (Test-NetConnection -ComputerName $TestHost -Port $Port -InformationLevel Quiet -WarningAction SilentlyContinue) {
                Write-Log "Network is ready."
                return $true
            }
        } catch {
            Write-Log "Network check failed: $($_.Exception.Message)"
        }
        Start-Sleep -Seconds $DelaySeconds
    }

    Write-Log "Network was not ready after retries."
    return $false
}

function Invoke-Installer {
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter()]
        [string] $Arguments = "",

        [Parameter()]
        [int[]] $SuccessCodes = @(0, 1641, 3010)
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Log "Installer not found: $Path"
        return $false
    }

    Write-Log "Starting installer: $Path $Arguments"
    $process = Start-Process -FilePath $Path -ArgumentList $Arguments -Wait -PassThru
    Write-Log "Installer exit code: $($process.ExitCode)"

    return ($process.ExitCode -in $SuccessCodes)
}

function Invoke-OfflineDomainJoin {
    $blob = Join-Path $configRoot "OfflineDomainJoinBlob.txt"
    $marker = Join-Path $markerRoot "OfflineDomainJoinRequested.marker"

    if (-not (Test-Path -LiteralPath $blob)) {
        Write-Log "No offline domain join blob found. Skipping offline domain join."
        return $false
    }

    if (Test-Path -LiteralPath $marker) {
        Write-Log "Offline domain join was already requested. Skipping."
        return $false
    }

    Write-Log "Requesting offline domain join using $blob."
    $output = & djoin.exe /requestODJ /loadfile $blob /windowspath C:\Windows /localos 2>&1
    $output | ForEach-Object { Write-Log $_ }

    if ($LASTEXITCODE -eq 0) {
        "Requested: $(Get-Date -Format o)" | Set-Content -LiteralPath $marker -Encoding ASCII
        Write-Log "Offline domain join request succeeded. Restart is required."
        return $true
    }

    Write-Log "Offline domain join request failed with exit code $LASTEXITCODE."
    return $false
}

function Invoke-OnlineDomainJoin {
    $settingsPath = Join-Path $configRoot "DomainJoin.json"
    $marker = Join-Path $markerRoot "OnlineDomainJoinRequested.marker"

    if (-not (Test-Path -LiteralPath $settingsPath)) {
        Write-Log "No online domain join settings file found. Skipping online domain join."
        return $false
    }

    if (Test-Path -LiteralPath $marker) {
        Write-Log "Online domain join was already requested. Skipping."
        return $false
    }

    $settings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    if (-not $settings.Enabled) {
        Write-Log "Online domain join config exists but Enabled is false."
        return $false
    }

    if (-not $settings.DomainName) {
        Write-Log "Online domain join config is missing DomainName."
        return $false
    }

    $credential = $null
    $credentialPath = Join-Path $configRoot "DomainJoinCredential.xml"
    $credentialJsonPath = Join-Path $configRoot "DomainJoinCredential.json"

    if (Test-Path -LiteralPath $credentialPath) {
        Write-Log "Loading domain join credential from encrypted XML file."
        $credential = Import-Clixml -LiteralPath $credentialPath
    } elseif (Test-Path -LiteralPath $credentialJsonPath) {
        Write-Log "Loading domain join credential from JSON file. Treat the USB and staged target copy as sensitive."
        $credentialJson = Get-Content -LiteralPath $credentialJsonPath -Raw | ConvertFrom-Json
        if (-not $credentialJson.UserName -or -not $credentialJson.Password) {
            Write-Log "DomainJoinCredential.json must contain UserName and Password."
            return $false
        }
        $securePassword = ConvertTo-SecureString ([string] $credentialJson.Password) -AsPlainText -Force
        $credential = [System.Management.Automation.PSCredential]::new([string] $credentialJson.UserName, $securePassword)
    } else {
        Write-Log "Credential file not found. Use offline domain join, manual join, or a protected delegated join credential."
        return $false
    }

    $params = @{
        DomainName = [string] $settings.DomainName
        Credential = $credential
        Force = $true
        ErrorAction = "Stop"
    }

    if ($settings.OUPath) {
        $params["OUPath"] = [string] $settings.OUPath
    }

    Write-Log "Joining domain $($settings.DomainName)."
    Add-Computer @params
    "Requested: $(Get-Date -Format o)" | Set-Content -LiteralPath $marker -Encoding ASCII
    Remove-Item -LiteralPath $credentialJsonPath, $credentialPath -Force -ErrorAction SilentlyContinue
    Write-Log "Removed staged domain join credential files from the target copy."
    Write-Log "Online domain join succeeded. Restart is required."
    return $true
}

function Install-MachineApps {
    $manifestPath = Join-Path $scriptRoot "MachineInstallers.json"
    if (-not (Test-Path -LiteralPath $manifestPath)) {
        Write-Log "No MachineInstallers.json found. Skipping machine app installs."
        return
    }

    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    foreach ($app in $manifest.Apps) {
        $name = [string] $app.Name
        $relativePath = [string] $app.Path
        $arguments = [string] $app.Arguments
        $marker = Join-Path $markerRoot ("MachineApp-{0}.marker" -f ($name -replace '[^A-Za-z0-9_.-]', '_'))

        if (Test-Path -LiteralPath $marker) {
            Write-Log "$name already installed according to marker."
            continue
        }

        $installerPath = Join-Path $scriptRoot $relativePath
        if (Invoke-Installer -Path $installerPath -Arguments $arguments) {
            "Installed: $(Get-Date -Format o)" | Set-Content -LiteralPath $marker -Encoding ASCII
            Write-Log "$name installed successfully."
        } else {
            Write-Log "$name did not install successfully."
        }
    }
}

function Complete-SystemTask {
    try {
        schtasks.exe /Delete /TN $taskName /F | Out-Null
        Write-Log "Deleted scheduled task $taskName."
    } catch {
        Write-Log "Could not delete scheduled task ${taskName}: $($_.Exception.Message)"
    }
}

Write-Log "Starting SYSTEM post-setup tasks."

try {
    $networkReady = Wait-ForNetwork
    if (-not $networkReady) {
        Write-Log "Network is not ready. Leaving scheduled task in place so it can retry at the next logon."
        exit 10
    }

    Install-MachineApps

    $restartNeeded = $false
    if (Invoke-OfflineDomainJoin) {
        $restartNeeded = $true
    } elseif (Invoke-OnlineDomainJoin) {
        $restartNeeded = $true
    }

    Complete-SystemTask

    if ($restartNeeded) {
        Write-Log "Restarting to complete domain join."
        Restart-Computer -Force
    }

    Write-Log "SYSTEM post-setup tasks complete."
    exit 0
} catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    exit 1
}
