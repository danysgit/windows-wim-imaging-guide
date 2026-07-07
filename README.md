# VM-Based Windows WIM Imaging Guide for Administrators

Last reviewed: 2026-07-07  
Scope: Windows 11 Pro and Enterprise image build and USB deployment using Hyper-V, Sysprep, Windows PE, and DISM WIM capture/apply

## Index

- [Summary](#summary)
- [Script Bundle](#script-bundle)
- [Prerequisites](#prerequisites)
- [Planning Checklist](#planning-checklist)
- [Phase 1: Prepare the Technician PC](#phase-1-prepare-the-technician-pc)
- [Phase 2: Build the Reference VM](#phase-2-build-the-reference-vm)
- [Phase 3: Generalize the VM](#phase-3-generalize-the-vm)
- [Phase 4: Capture the VM VHDX to a WIM](#phase-4-capture-the-vm-vhdx-to-a-wim)
- [Phase 5: Create the USB Content Staging Folders](#phase-5-create-the-usb-content-staging-folders)
- [Phase 6: Create the Unattend File](#phase-6-create-the-unattend-file)
- [Phase 7: Create Post-Setup Scripts](#phase-7-create-post-setup-scripts)
- [Phase 8: Create the WinPE Startup and Deployment Scripts](#phase-8-create-the-winpe-startup-and-deployment-scripts)
- [Phase 9: Build the Custom WinPE USB](#phase-9-build-the-custom-winpe-usb)
- [Phase 10: Deploy a Target Computer](#phase-10-deploy-a-target-computer)
- [Phase 11: Post-Deployment Validation](#phase-11-post-deployment-validation)
- [Driver Injection Guidance](#driver-injection-guidance)
- [OOBE and Answer File Configuration Details](#oobe-and-answer-file-configuration-details)
- [Operational Maintenance](#operational-maintenance)
- [Troubleshooting](#troubleshooting)
- [Official References](#official-references)

## Summary

This paper describes an end-to-end process for building a reusable Windows image in a Hyper-V reference virtual machine, generalizing it with Sysprep, capturing the VM's Windows partition to a `.wim` file, and deploying that image to physical computers from a custom Windows PE USB drive.

The high-level process is:

1. Plan the image: Windows edition, target hardware, drivers, licensing, applications, OOBE behavior, post-setup tasks, and rollback.
2. Prepare a technician PC with Hyper-V, Windows ADK Deployment Tools, and the Windows PE add-on.
3. Build a clean Windows reference VM.
4. Configure the VM so it is stable for imaging: Generation 2, UEFI, Secure Boot, no checkpoints, no saved-state dependency, and no guest disk encryption.
5. Install Windows updates and image-safe applications in Audit Mode.
6. Run Sysprep with `/generalize /oobe /shutdown`.
7. Mount the VM VHDX on the technician PC and capture the Windows partition to a WIM file.
8. Build a two-partition USB drive: FAT32 WinPE boot partition plus NTFS image partition.
9. Inject required storage, network, and input drivers into WinPE and stage the same driver packages for the deployed Windows image.
10. Boot a target computer from the USB, apply the WIM with DISM, inject drivers, copy answer files and post-setup automation, create UEFI boot files with BCDBoot, and reboot.
11. Complete OOBE or automated setup, run post-setup tasks, complete the Active Directory join, validate drivers and applications, and record image version/hash.

The approach uses a WIM because WIM deployment is flexible, file-based, hardware-tolerant when drivers are managed correctly, and easy to service with standard Microsoft tooling.

## Script Bundle

This repository includes an `ImageBuild` folder that mirrors the `C:\ImageBuild` working structure used throughout this paper.

- `ImageBuild\Scripts` contains technician-side capture and USB build scripts.
- `ImageBuild\PostSetup` contains scripts that are staged into the deployed Windows image and run after first boot/logon.
- `ImageBuild\UsbContent\Imaging` contains the WinPE menu and deployment scripts.
- `ImageBuild\UsbContent\Imaging\unattend` contains the sample answer file.
- `ImageBuild\Drivers`, `ImageBuild\Images`, `ImageBuild\Installers`, `ImageBuild\Logs`, and `ImageBuild\WinPE` are placeholder folders for local payloads and generated files.

Copy the contents of the repository's `ImageBuild` folder to `C:\ImageBuild` on the technician PC before following the build steps. Review the `.example` files under `ImageBuild\PostSetup` and rename only the templates that apply to the deployment.

## Prerequisites

### Microsoft Tool Download Links

Use Microsoft-owned download pages rather than copied direct installer URLs. The direct ADK, WinPE add-on, and ISO links can change as Microsoft publishes new builds or servicing updates.

Core downloads:

- [Microsoft Software Download hub](https://www.microsoft.com/en-us/software-download) - central page for Windows ISO and media downloads.
- [Download Windows 11](https://www.microsoft.com/en-us/software-download/windows11) - Windows 11 Installation Assistant, Media Creation Tool, and multi-edition x64 ISO download.
- [Evaluate Windows 11 Enterprise](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-11-enterprise) - time-limited Windows 11 Enterprise evaluation media for lab validation. Do not use evaluation media for production deployment unless your licensing and Microsoft terms allow it.

Deployment toolkit downloads:

- [Download and install the Windows ADK](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-install) - official Windows Assessment and Deployment Kit download page. Install at least the Deployment Tools feature.
- [Download Windows PE](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/download-winpe--windows-pe) - explains that WinPE is a separate ADK add-on and links back to the current ADK/WinPE add-on installers.
- [Download and install Windows ADK patches](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-servicing) - servicing updates for the ADK when Microsoft publishes security or reliability patches.

Built-in Windows tools used by this guide:

- Hyper-V is enabled as a Windows optional feature; there is no separate download for Windows 11 Pro or Enterprise.
- DISM, DiskPart, BCDBoot, Sysprep, PowerShell, and `djoin.exe` are included with Windows or installed as part of the ADK/WinPE toolchain.

### Technician PC

Use a dedicated administrator workstation. Do not build production images on a daily-use laptop if you can avoid it.

Minimum requirements:

- Windows 11 Pro or Enterprise with Hyper-V.
- Local administrator rights.
- CPU virtualization enabled in firmware.
- 16 GB RAM minimum; 32 GB or more recommended.
- 250 GB free SSD storage minimum for VM disks, temporary captures, logs, and image archives.
- Reliable wired network if copying images to or from a file share.
- Windows PowerShell 5.1 and the Hyper-V PowerShell module.
- Windows ADK Deployment Tools.
- Windows PE add-on for the Windows ADK.

Microsoft's current ADK documentation states that the ADK and Windows PE add-on are used to customize Windows images and create WinPE media. Always verify the current ADK page before building a new image generation, and use an ADK/WinPE version that supports the Windows 11 release you are deploying.

### Installation Media

Use official Windows installation media for the edition you are licensed to deploy.

Recommended edition decision:

- Use Windows 11 Pro if target devices are licensed for Pro and the organization does not require Enterprise-only capabilities.
- Use Windows 11 Enterprise if the organization has valid Enterprise licensing and needs Enterprise features, centralized activation, advanced security/management features, or strict fleet standardization.

For best compatibility, build and deploy the same Windows 11 edition that target devices are licensed to run. This guide assumes x64 Windows 11 Pro or Enterprise media.

### USB Drive

Recommended USB media:

- 64 GB minimum for a lean image.
- 128 GB or larger recommended for real production images with drivers, installers, and logs.
- USB 3.1/3.2 flash drive or external SSD.
- Known-good brand with reliable sustained write performance.
- No important data on the drive; the preparation script can erase it.

The recommended layout is:

```text
Partition 1: WINPE   FAT32   4 GB       UEFI-bootable Windows PE files
Partition 2: Images  NTFS    remaining  WIM, scripts, drivers, installers, logs
```

FAT32 is used for broad UEFI boot compatibility. NTFS is used because a production `.wim` can be larger than FAT32's per-file limit.

### Drivers

Collect drivers before deployment. At minimum, collect:

- Storage controller drivers, especially Intel RST/VMD, RAID, or vendor storage drivers required for WinPE to see the internal SSD.
- Wired Ethernet drivers for WinPE.
- USB Ethernet dock drivers if technicians use USB-C docks.
- Keyboard, touchpad, HID, or Serial IO drivers if the target model needs them in WinPE.
- Wi-Fi drivers if post-deployment network availability depends on Wi-Fi.
- Vendor chipset and critical platform drivers for first Windows boot.

Use unpacked `.inf`, `.sys`, and `.cat` driver packages where possible. DISM and `drvload` operate on driver `.inf` files, not vendor GUI installers unless those installers are extracted first.

Suggested folder layout:

```text
C:\ImageBuild
  Drivers
    Storage
    Network
    Input
    Platform
  Images
  Installers
  Logs
  PostSetup
  Scripts
  WinPE
```

### Applications

Applications placed directly in the reference image should be stable, machine-wide, and safe to clone.

Good candidates:

- MSI or EXE applications installed per-machine.
- Office or productivity suites deployed using supported enterprise deployment tools.
- Runtime dependencies such as Visual C++ redistributables, .NET runtimes, WebView2, Java if required, or vendor agent prerequisites.
- VPN clients only if they do not generate unique machine identity during installation.
- Browser, PDF, remote support, printer support, and internal line-of-business apps that do not bind to the original VM identity.
- MSIX/AppX packages provisioned for all users, not installed only for the current administrator profile.

Poor candidates for the reference image:

- Security or RMM agents that generate unique IDs at install time, unless the vendor explicitly supports cloning after Sysprep.
- Endpoint detection agents that should enroll per physical device.
- Apps licensed per device at install time.
- Per-user Store apps installed only in one profile.
- Apps tied to a domain account, user certificate, TPM state, machine SID, or hardware serial number.
- Hardware vendor utilities that install model-specific services for a different hardware family.

Install identity-sensitive applications during post-setup, after the target computer has its final hostname, hardware identity, network, and Active Directory domain membership.

## Planning Checklist

Complete this before building the reference VM.

### Define the Image Contract

Record:

- Image name, owner, and versioning convention.
- Windows edition, architecture, and release.
- Target device models and minimum disk size.
- Firmware mode: UEFI only is recommended for modern Windows 11 deployment.
- Secure Boot state.
- Storage controller mode: AHCI, RAID, VMD, or vendor-specific.
- Required drivers for WinPE and deployed Windows.
- Apps included in image versus apps installed after first boot.
- Activation method: OEM digital entitlement, KMS, MAK, subscription activation, or another licensed method.
- Active Directory domain join method.
- Local break-glass administrator policy.
- OOBE behavior.
- BitLocker policy and recovery key escrow method.
- Logging and artifact retention location.

### Decide What OOBE Should Do

You can hide many OOBE screens with an unattend file, but you cannot reliably "skip everything" unless every required choice has a valid answer. If OOBE needs a user account, network, region, or license decision and the answer file does not provide it, Windows will display the relevant page.

Choose one primary OOBE method.

#### Method 1: Technician-completed OOBE

Leave OOBE visible and let a technician or user complete setup interactively. Use this when the deployment volume is low or when account and network choices vary by device.

#### Method 2: Partially automated OOBE with unattend

Use unattend settings to hide known prompts such as EULA, wireless setup, online account screens, and OEM registration screens. Use this when most first-run choices are standard but a technician still needs to review the final state.

#### Method 3: Staging account plus post-setup automation

Create a temporary local administrator for staging, run post-setup scripts, then rotate or disable the account after Active Directory join and validation. Use this only when your security policy allows a controlled staging account.

### Decide How Domain Join Will Happen

All deployed machines are expected to be Active Directory domain joined. Choose one domain-join method.

#### Method 1: Manual domain join

Join the computer manually after imaging. Use this when deployment volume is low or when technicians must inspect each machine before joining it.

#### Method 2: Online scripted domain join

Run `Add-Computer` from a post-setup script using a secure, least-privileged credential delivery method. Use this only when credentials can be protected and rotated properly.

#### Method 3: Offline domain join

Use `djoin.exe` with a per-device blob generated before deployment. Use this when you want to avoid placing reusable domain credentials on the imaging USB.

Do not embed reusable domain administrator credentials in a USB script. If credentials are required, use a least-privileged join account, rotate it, store it outside the image, and protect the USB as sensitive media.

### Decide How User-Context Apps Will Install

Some applications must install in each user's profile. Choose one primary user-context installation method.

#### Method 1: Active Setup

Use an Active Setup registry key under HKLM to run a command once for each user at logon. This guide includes an Active Setup example because it is simple and works without a full deployment platform.

#### Method 2: Logon scheduled task

Use a scheduled task triggered at user logon. Use this when you need richer trigger conditions or retry behavior than Active Setup provides.

#### Method 3: Group Policy or software deployment tooling

Use Group Policy or software deployment tooling. Use this when user-context app delivery is already managed centrally.

## Phase 1: Prepare the Technician PC

### Enable Hyper-V

Hyper-V is available on Windows 11 Pro and Enterprise. Complete the checks below before creating the reference VM.

#### Step 1: Confirm the Windows edition supports Hyper-V

Open PowerShell or Command Prompt and run:

```powershell
Get-ComputerInfo | Select-Object WindowsProductName, OsArchitecture
```

Continue only if the edition is Windows 11 Pro or Enterprise. If the technician PC is running another edition, upgrade the edition or use a different technician PC.

#### Step 2: Confirm hardware virtualization is enabled

Run:

```powershell
systeminfo.exe
```

Near the bottom of the output, review the Hyper-V requirement lines. On a machine where Hyper-V is not already running, the following should show `Yes`:

```text
VM Monitor Mode Extensions: Yes
Virtualization Enabled In Firmware: Yes
Second Level Address Translation: Yes
Data Execution Prevention Available: Yes
```

If `Virtualization Enabled In Firmware` is `No`, reboot into the computer's firmware setup and enable the vendor's virtualization option. Common names include:

- Intel Virtualization Technology, Intel VT-x, or Intel VT-d.
- AMD-V, SVM Mode, or IOMMU.

Save firmware changes and boot back into Windows.

#### Step 3: Install or enable Hyper-V

Choose one of the methods below. Do not run all three unless the first method fails or you are intentionally validating the installation with a second command-line method.

##### Step 3.1: Method 1 - Windows Features GUI

Use this method if you prefer a graphical setup path:

1. Sign in with a local administrator account.
2. Open the Start menu.
3. Search for `Turn Windows features on or off`.
4. Open the Windows Features dialog.
5. Check `Hyper-V`.
6. Expand `Hyper-V` and confirm both child options are selected:
   - `Hyper-V Management Tools`
   - `Hyper-V Platform`
7. Click `OK`.
8. Allow Windows to install the feature.
9. Restart when prompted.

After reboot, open the Start menu and search for `Hyper-V Manager`, or run:

```powershell
virtmgmt.msc
```

##### Step 3.2: Method 2 - PowerShell

Use this method for repeatable technician PC setup.

Open PowerShell as Administrator and run:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
```

Restart when prompted.

##### Step 3.3: Method 3 - DISM

DISM is an equivalent command-line option:

```powershell
DISM /Online /Enable-Feature /All /FeatureName:Microsoft-Hyper-V
```

Restart after the operation completes.

#### Step 4: Verify Hyper-V is installed

After restart, run:

```powershell
Get-Command New-VM
Get-VMHostSupportedVersion
```

Also confirm Hyper-V Manager opens:

```powershell
virtmgmt.msc
```

If `Get-Command New-VM` fails, install the Hyper-V management tools from Windows Features or rerun the PowerShell enablement command from an elevated prompt.

### Install Windows ADK and Windows PE Add-On

Download and install:

1. Windows ADK.
2. Windows PE add-on for the same ADK version.

When installing the ADK, select at least:

- Deployment Tools.
- Windows System Image Manager if you plan to validate or author unattend files with WSIM.

Confirm the Deployment Tools environment exists:

```powershell
Test-Path "C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\DandISetEnv.bat"
```

Confirm WinPE files exist:

```powershell
Test-Path "C:\Program Files (x86)\Windows Kits\10\Assessment and Deployment Kit\Windows Preinstallation Environment"
```

### Create the Build Folder Layout

```powershell
$root = "C:\ImageBuild"
New-Item -ItemType Directory -Force -Path `
  "$root\Drivers\Storage", `
  "$root\Drivers\Network", `
  "$root\Drivers\Input", `
  "$root\Drivers\Platform", `
  "$root\Images", `
  "$root\Installers", `
  "$root\Logs", `
  "$root\PostSetup", `
  "$root\Scripts", `
  "$root\WinPE"
```

Use the build folders this way:

- `C:\ImageBuild\Drivers` - extracted `.inf` driver packages used for WinPE driver injection and offline Windows driver injection.
- `C:\ImageBuild\Installers` - application installer payloads that should be copied to the USB and staged onto the imaged computer for post-setup installation.
- `C:\ImageBuild\PostSetup` - scripts that run after the computer is imaged and boots into Windows. Use this for tasks that should happen on the final physical machine, such as Active Directory join tasks, RMM/EDR/security agents that generate unique device identity, hardware-specific finalization, and per-user app installation triggers. Normal machine-wide applications that are safe to clone can be installed in the reference VM before Sysprep.
- `C:\ImageBuild\Scripts` - technician-side build scripts from this guide, such as WIM capture and USB creation scripts. These run on the technician PC, not on the newly imaged computer.
- `C:\ImageBuild\Images` - captured WIM files and image readiness markers.
- `C:\ImageBuild\Logs` - build, capture, DISM, and USB creation logs.

## Phase 2: Build the Reference VM

### Recommended VM Settings

Use a Generation 2 VM for Windows 11.

Recommended configuration:

```text
Generation:                 2
Firmware:                   UEFI
Secure Boot:                Enabled, Microsoft Windows template
Virtual TPM:                Enabled if required by Windows 11 media or policy
Shielded VM:                Disabled
Memory:                     8 GB minimum, 12-16 GB recommended
Processors:                 2 minimum, 4 recommended
Disk:                       Dynamic VHDX, 80-128 GB minimum
Network:                    Default Switch for updates
Checkpoints:                Disabled
Automatic checkpoints:      Disabled
Guest BitLocker:            Disabled before capture
Dynamic Memory:             Optional; static memory is simpler during builds
Enhanced Session Mode:      Optional
```

Why these settings matter:

- Generation 2 gives a UEFI boot path like modern physical devices.
- Secure Boot should match production where possible.
- Windows 11 may require TPM during setup, but BitLocker or device encryption should not be active inside the captured image.
- Checkpoints are convenient while experimenting, but they are a bad operational dependency for a generalized image. Disable them for the reference VM once the image build is serious.
- Do not capture a running, paused, saved, or checkpoint-dependent VM. Capture only after Sysprep has shut it down.

### Select VM Networking

The reference VM needs network access for Windows updates and application downloads. On a normal Windows 11 Hyper-V installation, the `Default Switch` should already exist and is usually enough for the reference VM.

Open PowerShell as Administrator and confirm the switch exists:

```powershell
Get-VMSwitch | Format-Table Name, SwitchType, NetAdapterInterfaceDescription
```

If `Default Switch` appears, use it when creating the reference VM. If it is missing or unsuitable, use the troubleshooting section `Default Switch Is Missing Or Unsuitable`.

PowerShell example:

```powershell
$vmName = "Win11-Reference"
$vmRoot = "C:\Hyper-V\$vmName"
$vhdPath = "$vmRoot\$vmName.vhdx"
$switchName = "Default Switch"

if (-not (Get-VMSwitch -Name $switchName -ErrorAction SilentlyContinue)) {
    throw "Hyper-V Default Switch was not found. See troubleshooting: Default Switch Is Missing Or Unsuitable."
}

New-Item -ItemType Directory -Force -Path $vmRoot | Out-Null

New-VM `
  -Name $vmName `
  -Generation 2 `
  -MemoryStartupBytes 12GB `
  -NewVHDPath $vhdPath `
  -NewVHDSizeBytes 128GB `
  -Path $vmRoot `
  -SwitchName $switchName

Set-VMProcessor -VMName $vmName -Count 4
Set-VM -Name $vmName -CheckpointType Disabled
Set-VM -Name $vmName -AutomaticCheckpointsEnabled $false
Set-VMFirmware -VMName $vmName -EnableSecureBoot On -SecureBootTemplate "MicrosoftWindows"

# Enable vTPM when Windows 11 setup or policy requires it.
Set-VMKeyProtector -VMName $vmName -NewLocalKeyProtector
Enable-VMTPM -VMName $vmName
```

Attach the Windows ISO:

```powershell
$isoPath = "C:\ISO\Win11.iso"
Add-VMDvdDrive -VMName $vmName -Path $isoPath
Set-VMFirmware -VMName $vmName -FirstBootDevice (Get-VMDvdDrive -VMName $vmName)
Start-VM $vmName
```

### Install Windows

Install Windows normally in the VM:

1. Boot from the ISO.
2. Choose the licensed edition you plan to deploy.
3. Delete any partitions on the VM disk and install to unallocated space.
4. Let setup reboot until OOBE appears.
5. At the first OOBE screen, press `Ctrl+Shift+F3`.

Windows reboots into Audit Mode and opens Sysprep. Close the Sysprep window for now. You will run Sysprep manually later.

### Work in Audit Mode

In Audit Mode:

1. Install cumulative updates and required drivers for the VM if Windows Update offers them.
2. Install image-safe applications.
3. Provision machine-wide MSIX/AppX applications for all users if needed.
4. Configure machine-wide settings only.
5. Avoid signing into personal, domain, or application accounts.
6. Avoid creating user-specific state that should not appear on deployed devices.
7. Avoid enabling BitLocker.
8. Avoid installing identity-sensitive management/security agents unless the vendor explicitly supports cloning.

Useful checks:

```powershell
Get-ComputerInfo | Select-Object WindowsProductName, OsVersion, OsArchitecture
manage-bde -status
Get-AppxProvisionedPackage -Online | Sort-Object DisplayName | Select-Object DisplayName, PackageName
Get-AppxPackage -AllUsers | Sort-Object Name | Select-Object Name, PackageFullName
```

If BitLocker or device encryption is active, decrypt before capture:

```powershell
manage-bde -off C:
manage-bde -status C:
```

Wait until encryption percentage is 0.

### Install Applications Correctly

Choose the method that matches the application package type.

#### Method 1: MSI package

```powershell
Start-Process msiexec.exe -ArgumentList '/i "C:\Installers\App.msi" /qn /norestart' -Wait -PassThru
```

#### Method 2: EXE installer

```powershell
Start-Process "C:\Installers\Setup.exe" -ArgumentList "/quiet /norestart" -Wait -PassThru
```

#### Method 3: Provision an MSIX/AppX package for all users

```powershell
Add-AppxProvisionedPackage `
  -Online `
  -PackagePath "C:\Installers\ExampleApp\ExampleApp_x64.msix" `
  -DependencyPackagePath @(
    "C:\Installers\ExampleApp\Dependencies\Dependency1_x64.appx",
    "C:\Installers\ExampleApp\Dependencies\Dependency2_x64.msix"
  ) `
  -SkipLicense
```

The key distinction:

- `Add-AppxPackage` installs for the current user. Do not use this in the reference VM for user-context app installation before Sysprep.
- `Add-AppxProvisionedPackage` stages the package in the Windows image so new users receive it. This is not the same as installing a user-context app for the current Audit Mode profile.

For reference images, only use this method for MSIX/AppX packages that are meant to be provisioned for all users and that you have tested through Sysprep. True user-context apps should be installed after the computer is imaged, usually through the `C:\ImageBuild\PostSetup` user-logon process or another domain-managed software deployment process.

Important Sysprep warning:

- Do not open Microsoft Store and update or install Store apps in the Audit Mode user profile before Sysprep.
- Do not use `Add-AppxPackage` to install an app only for the current user before Sysprep.
- Sysprep can fail if an AppX/MSIX package is installed for a user but is not provisioned for all users, or if provisioned Store apps are updated in a way that creates a per-user package mismatch.
- If an app is not designed to be provisioned cleanly for all users, install it after deployment instead.

### Clean Up Before Sysprep

Recommended cleanup:

```powershell
Dism /Online /Cleanup-Image /StartComponentCleanup
Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item "C:\Windows\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
wevtutil el | ForEach-Object { wevtutil cl $_ } 2>$null
```

Do not use aggressive cleanup tools that remove Windows components, reset app registrations, or strip provisioned packages. They often create Sysprep or servicing problems.

## Phase 3: Generalize the VM

Run Sysprep from an elevated Command Prompt inside the VM:

```cmd
C:\Windows\System32\Sysprep\Sysprep.exe /generalize /oobe /shutdown
```

Do not use Sysprep VM mode for this workflow. VM mode is only for deploying a VHD as a VHD to a VM or hypervisor with a matching hardware profile. This guide captures the VM's Windows partition to a WIM for physical deployment, so use normal `/generalize`.

After Sysprep shuts down:

- Do not boot the reference VM again before capture.
- Do not apply checkpoints.
- Do not edit the guest OS from another boot environment unless you understand the impact.
- Preserve the VHDX as the source-of-record for that image version.

Verify the VM is off:

```powershell
Get-VM -Name "Win11-Reference" | Select-Object Name, State
```

## Phase 4: Capture the VM VHDX to a WIM

### Step 1: Mount the reference VM VHDX

Choose one method to mount the VHDX on the technician PC. Mount the disk read-only whenever possible.

#### Step 1.1: Method 1 - Disk Management

1. Open Disk Management.
2. Select `Action > Attach VHD`.
3. Browse to the reference VM `.vhdx`.
4. Attach read-only if available.
5. Find the Windows partition.
6. Assign a temporary drive letter if one was not assigned, such as `V:`.
7. Confirm `V:\Windows` exists.

#### Step 1.2: Method 2 - PowerShell

```powershell
Mount-VHD -Path "C:\Hyper-V\Win11-Reference\Win11-Reference.vhdx" -ReadOnly
Get-Disk | Sort-Object Number | Format-Table Number, FriendlyName, BusType, Size, OperationalStatus
Get-Volume | Sort-Object DriveLetter | Format-Table DriveLetter, FileSystemLabel, FileSystem, Size
```

If the Windows volume has no letter, assign one in Disk Management or with PowerShell after identifying the correct partition.

### Step 2: Capture the mounted Windows partition

Use the capture script below after the mounted Windows partition has a drive letter and `V:\Windows` or the equivalent path exists.

#### Capture Script: `Capture-MountedWindowsToWim.ps1`

Save this as:

```text
C:\ImageBuild\Scripts\Capture-MountedWindowsToWim.ps1
```

```powershell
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
```

Run it:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
C:\ImageBuild\Scripts\Capture-MountedWindowsToWim.ps1 `
  -CaptureDir "V:\" `
  -ImageRoot "C:\ImageBuild\Images" `
  -ImageName "CustomBase.wim" `
  -ImageDisplayName "CustomBase" `
  -Description "Windows 11 Pro reference image"
```

What the script does:

- Requires elevation because DISM capture and mounted VHD work are administrative tasks.
- Confirms the capture directory exists and contains `Windows`.
- Confirms Sysprep completed by checking `Sysprep_succeeded.tag`.
- Copies Sysprep Panther logs into the image log folder for troubleshooting.
- Writes a WIM exclusion file to avoid capturing paging files, recycle bins, temporary files, and other unwanted data.
- Moves any existing WIM aside instead of overwriting it silently.
- Runs `dism.exe /Capture-Image` with max compression, integrity checking, and verification.
- Runs `dism.exe /Get-WimInfo` to verify WIM metadata.
- Calculates a SHA256 hash and writes a readiness marker.

After capture, detach the VHDX:

```powershell
Dismount-VHD -Path "C:\Hyper-V\Win11-Reference\Win11-Reference.vhdx"
```

## Phase 5: Create the USB Content Staging Folders

Create the staging folder that will hold the WinPE menu, deployment scripts, and unattend file. The actual files are created in the next phases and saved directly into these paths.

```text
C:\ImageBuild\UsbContent
  Imaging
    unattend
```

Create the folders:

```powershell
New-Item -ItemType Directory -Force -Path `
  "C:\ImageBuild\UsbContent\Imaging\unattend" | Out-Null
```

Required file locations after the next phases are complete:

- `C:\ImageBuild\Images\CustomBase.wim` - captured Windows image from Phase 4.
- `C:\ImageBuild\UsbContent\Imaging\unattend\Unattend.xml` - answer file created in Phase 6.
- `C:\ImageBuild\PostSetup\PostOobe-System.ps1` - post-imaging SYSTEM script created in Phase 7.
- `C:\ImageBuild\PostSetup\PostOobe-User.ps1` - post-imaging per-user script created in Phase 7.
- `C:\ImageBuild\Scripts\Startnet.cmd` - WinPE startup script created in Phase 8 and injected into `boot.wim`.
- `C:\ImageBuild\UsbContent\Imaging\WINPE-MENU.cmd` - WinPE menu script created in Phase 8.
- `C:\ImageBuild\UsbContent\Imaging\SHOW-DISKS.cmd` - WinPE disk display script created in Phase 8.
- `C:\ImageBuild\UsbContent\Imaging\LOAD-DRIVERS.cmd` - WinPE driver-load script created in Phase 8.
- `C:\ImageBuild\UsbContent\Imaging\DEPLOY-WIM-LOCAL.cmd` - WinPE deployment script created in Phase 8.
- `C:\ImageBuild\Scripts\Build-CustomWinPEUsb.ps1` - technician-side USB creation script created in Phase 9.
- `C:\ImageBuild\Drivers` - extracted driver packages staged earlier.
- `C:\ImageBuild\Installers` - optional post-setup installer payloads staged earlier.

The USB build script later copies these locations to the USB:

- `C:\ImageBuild\UsbContent\Imaging` to the USB `Imaging` folder.
- `C:\ImageBuild\Images\CustomBase.wim` to the USB `Images` folder.
- `C:\ImageBuild\Drivers` to the USB `Drivers` folder.
- `C:\ImageBuild\Installers` to the USB `Installers` folder.
- `C:\ImageBuild\PostSetup` to the USB `PostSetup` folder.

## Phase 6: Create the Unattend File

Save this as:

```text
C:\ImageBuild\UsbContent\Imaging\unattend\Unattend.xml
```

This example:

- Generates a random computer name with `*`.
- Sets timezone and locale.
- Registers a SYSTEM scheduled task to run post-setup automation after logon.
- Registers Active Setup to run a user-context script once per user.
- Hides several OOBE pages.
- Optionally creates a local staging administrator account.

Replace or remove the local account block according to your security policy. Do not store a production password in documentation or source control.

```xml
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <ComputerName>*</ComputerName>
      <TimeZone>Eastern Standard Time</TimeZone>
    </component>

    <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>Register SYSTEM post-setup task</Description>
          <Path>cmd.exe /c schtasks.exe /Create /TN "ImageBuild\PostSetup-System" /SC ONLOGON /RU SYSTEM /RL HIGHEST /TR "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\ProgramData\ImageBuild\PostSetup\PostOobe-System.ps1" /F</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>2</Order>
          <Description>Register per-user post-setup script with Active Setup</Description>
          <Path>cmd.exe /c reg.exe add "HKLM\SOFTWARE\Microsoft\Active Setup\Installed Components\ImageBuild-UserSetup" /v StubPath /t REG_SZ /d "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\ProgramData\ImageBuild\PostSetup\PostOobe-User.ps1" /f</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>3</Order>
          <Description>Set Active Setup version</Description>
          <Path>cmd.exe /c reg.exe add "HKLM\SOFTWARE\Microsoft\Active Setup\Installed Components\ImageBuild-UserSetup" /v Version /t REG_SZ /d "1,0" /f</Path>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>

  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <InputLocale>en-US</InputLocale>
      <SystemLocale>en-US</SystemLocale>
      <UILanguage>en-US</UILanguage>
      <UserLocale>en-US</UserLocale>
    </component>

    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideLocalAccountScreen>true</HideLocalAccountScreen>
        <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>

      <!-- Optional. Replace with a policy-compliant account strategy or remove this block. -->
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>LocalStagingAdmin</Name>
            <DisplayName>Local Staging Admin</DisplayName>
            <Group>Administrators</Group>
            <Password>
              <Value>REPLACE_WITH_A_SECURE_DEPLOYMENT_PASSWORD</Value>
              <PlainText>true</PlainText>
            </Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
    </component>
  </settings>
</unattend>
```

Important notes:

- `RunSynchronous` in the `specialize` pass runs in the SYSTEM context.
- Commands run in order and must finish before the next command starts.
- OOBE settings hide screens only when the corresponding setup requirements are satisfied.
- `HideOnlineAccountScreens` and local account behavior can vary by Windows release, edition, network state, and organizational policy.
- Use Windows System Image Manager to validate the answer file against the Windows image catalog when possible.

## Phase 7: Create Post-Setup Scripts

### SYSTEM Post-Setup Script: `PostOobe-System.ps1`

Save this as:

```text
C:\ImageBuild\PostSetup\PostOobe-System.ps1
```

This script runs as SYSTEM after first logon. It can install machine-context software, perform an offline domain join request, optionally perform an online domain join, and then remove its scheduled task.

```powershell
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
```

Machine installer manifest example:

Save as:

```text
C:\ImageBuild\PostSetup\MachineInstallers.json
```

```json
{
  "Apps": [
    {
      "Name": "Example MSI App",
      "Path": "Installers\\ExampleApp\\ExampleApp.msi",
      "Arguments": "/qn /norestart"
    },
    {
      "Name": "Example EXE Agent",
      "Path": "Installers\\ExampleAgent\\Setup.exe",
      "Arguments": "/quiet /norestart"
    }
  ]
}
```

### Domain Join Preparation

Choose one method.

#### Method 1: Offline domain join with one blob per computer

Use this when you want to avoid putting a reusable domain join password on the imaging USB. This is the more controlled method, but it requires generating and staging a unique blob for each target computer.

Run this on a domain-joined admin workstation with rights to create the computer account:

```cmd
djoin.exe /provision /domain contoso.com /machine PC-1001 /machineou "OU=Workstations,DC=contoso,DC=com" /savefile C:\ImageBuild\PostSetup\Config\OfflineDomainJoinBlob.txt
```

Each computer should receive a unique blob and intended computer name. For bulk deployments, generate one blob per target and stage the correct blob during deployment or after serial-number detection.

#### Method 2: Online domain join with one delegated credential set

Use this when creating per-device offline domain join blobs is too time-consuming and the imaging USB can be handled as sensitive media. This method uses one temporary, least-privileged Active Directory account to join computers to the domain during post-setup.

Security requirements:

- Do not use a Domain Admin account.
- Create or use a dedicated account such as `CONTOSO\JoinWorkstations`.
- Delegate only the rights needed to create or join computer objects in the target OU.
- Use this credential only for the deployment window.
- Disable, rotate, or delete the account after the imaging project.
- Treat every USB containing the credential file as sensitive until the account is rotated.

Create the config folder:

```powershell
New-Item -ItemType Directory -Force -Path "C:\ImageBuild\PostSetup\Config"
```

Create the online domain join settings file:

Save as:

```text
C:\ImageBuild\PostSetup\Config\DomainJoin.json
```

```json
{
  "Enabled": true,
  "DomainName": "contoso.com",
  "OUPath": "OU=Workstations,DC=contoso,DC=com"
}
```

Create the delegated join credential file:

Save as:

```text
C:\ImageBuild\PostSetup\Config\DomainJoinCredential.json
```

```json
{
  "UserName": "CONTOSO\\JoinWorkstations",
  "Password": "REPLACE_WITH_TEMPORARY_JOIN_ACCOUNT_PASSWORD"
}
```

How this works during deployment:

- `DEPLOY-WIM-LOCAL.cmd` copies `C:\ImageBuild\PostSetup` to `C:\ProgramData\ImageBuild\PostSetup` inside the applied Windows image.
- `Unattend.xml` registers the SYSTEM post-setup task.
- After Windows boots and a logon occurs, `PostOobe-System.ps1` reads `DomainJoin.json`.
- The script creates a credential from `DomainJoinCredential.json`.
- The script runs `Add-Computer` with the configured domain, OU, and delegated credential.
- After a successful join request, the script removes the staged credential files from the target copy and restarts the computer.

Important credential warning:

- `Export-Clixml` credentials are encrypted to the user and computer where they are created.
- A credential XML created on the technician PC will not automatically decrypt on a newly imaged target.
- For unattended USB deployment, the JSON credential file is simpler and more portable, but it stores a reusable secret in a readable form.
- Protect the USB physically and rotate the delegated join account after deployment.
- Prefer offline domain join when you need to avoid storing any reusable domain credential on deployment media.

What the SYSTEM script does:

- Writes logs under `C:\ProgramData\ImageBuild\Logs`.
- Writes marker files under `C:\ProgramData\ImageBuild\Markers` so tasks do not repeat endlessly.
- Waits for network availability before running network-dependent tasks.
- If networking is not ready after the retry window, exits without deleting the scheduled task so the task can retry at the next logon.
- Installs machine-context apps listed in `MachineInstallers.json`.
- Requests offline domain join if a blob exists.
- Attempts online domain join only if explicitly configured and credentials are available.
- Deletes the scheduled task registered by unattend.
- Restarts when a domain join requires it.

### User Post-Setup Script: `PostOobe-User.ps1`

Save this as:

```text
C:\ImageBuild\PostSetup\PostOobe-User.ps1
```

This script runs once per user through Active Setup. It can install user-context MSIX/AppX applications or call a software deployment tool.

```powershell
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
```

What the user script does:

- Runs once per user because Active Setup calls it at first logon.
- Writes per-user markers so it does not repeat unnecessarily.
- Installs a local MSIX/AppX package with dependencies if staged.
- Can fall back to `winget` if you enable that block.
- Registers a RunOnce retry if dependencies such as App Installer or network are not ready.

## Phase 8: Create the WinPE Startup and Deployment Scripts

### WinPE Logging Standard

All scripted WinPE actions should write diagnostics to the USB `Images` partition under `\Logs`. This is important because the WinPE RAM drive is lost after reboot.

The scripts in this guide use these persistent logs:

- `Logs\WinPE-Latest.log` - overwritten at each WinPE boot; quickest place to inspect the latest session.
- `Logs\WinPE-Session.log` - appended across WinPE boots; shows menu actions and script start/end markers.
- `Logs\Deploy-WIM.log` - deployment-specific log with DiskPart, DISM, BCDBoot, Robocopy, and file-copy output.
- `Logs\DISM-Apply-WIM.log` - detailed DISM log for image application.
- `Logs\DISM-Add-Drivers.log` - detailed DISM log for offline driver injection.

Logging rules:

- Keep the USB inserted until the deployment script finishes so logs can be written.
- Run deployment through the WinPE menu, not by typing ad hoc commands, when you want a complete diagnostic trail.
- If you open the interactive command prompt from the menu, commands typed manually are not automatically captured unless you redirect them yourself.
- If a target fails, return the USB to the technician PC and inspect the `Logs` folder on the USB `Images` partition.

### WinPE Progress Display Standard

The WinPE deployment scripts should also show clear visual progress on screen. The technician should not have to guess whether the process is still working.

The deployment script in this guide displays:

- A numbered stage banner before each major action.
- The exact destructive disk confirmation prompt before wiping the disk.
- DISM progress output during WIM apply.
- DISM progress output during offline driver injection.
- File-copy output while staging post-setup payloads.
- A final success banner with USB removal instructions.

Expected deployment stages:

```text
[1/7] Loading WinPE drivers
[2/7] Showing disks and selecting target
[3/7] Partitioning target disk
[4/7] Applying Windows image
[5/7] Injecting drivers into deployed Windows
[6/7] Staging post-setup files
[7/7] Creating UEFI boot files
```

### WinPE Startup: `Startnet.cmd`

Save this as:

```text
C:\ImageBuild\Scripts\Startnet.cmd
```

This file is copied into `boot.wim` as `X:\Windows\System32\Startnet.cmd`.

```cmd
@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "BOOTLOG=X:\Windows\Temp\WinPE-Boot.log"
> "%BOOTLOG%" echo ============================================================
>> "%BOOTLOG%" echo WinPE boot started: %DATE% %TIME%
>> "%BOOTLOG%" echo Computer: %COMPUTERNAME%
>> "%BOOTLOG%" echo ============================================================

>> "%BOOTLOG%" echo Starting wpeinit...
wpeinit >> "%BOOTLOG%" 2>&1
>> "%BOOTLOG%" echo wpeinit exit code: %ERRORLEVEL%

set "MENU="
set "IMAGING_ROOT="

for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if exist "%%D:\Imaging\WINPE-MENU.cmd" (
        set "MENU=%%D:\Imaging\WINPE-MENU.cmd"
        set "IMAGING_ROOT=%%D:"
        goto foundmenu
    )
)

:foundmenu
if defined MENU (
    if not exist "%IMAGING_ROOT%\Logs" md "%IMAGING_ROOT%\Logs" >nul 2>&1
    set "IMAGING_LOG=%IMAGING_ROOT%\Logs\WinPE-Session.log"
    set "IMAGING_LATEST_LOG=%IMAGING_ROOT%\Logs\WinPE-Latest.log"

    > "!IMAGING_LATEST_LOG!" echo Latest WinPE imaging boot session
    >> "!IMAGING_LATEST_LOG!" echo Started: %DATE% %TIME%
    >> "!IMAGING_LATEST_LOG!" echo Imaging root: %IMAGING_ROOT%\
    >> "!IMAGING_LATEST_LOG!" echo Menu: %MENU%
    type "%BOOTLOG%" >> "!IMAGING_LATEST_LOG!"

    >> "!IMAGING_LOG!" echo.
    >> "!IMAGING_LOG!" echo ============================================================
    >> "!IMAGING_LOG!" echo WinPE imaging session started: %DATE% %TIME%
    >> "!IMAGING_LOG!" echo Imaging root: %IMAGING_ROOT%\
    >> "!IMAGING_LOG!" echo Menu: %MENU%
    type "%BOOTLOG%" >> "!IMAGING_LOG!"

    call "%MENU%"
) else (
    >> "%BOOTLOG%" echo Imaging menu was not found on attached drives.
    echo Imaging menu was not found on attached drives.
    echo Opening command prompt.
    cmd
)
```

What `Startnet.cmd` does:

- Initializes WinPE networking and Plug and Play with `wpeinit`.
- Searches all likely drive letters for `\Imaging\WINPE-MENU.cmd`.
- Creates persistent logs on the USB image partition.
- Launches the menu automatically.
- Falls back to a command prompt if the menu is missing.

### WinPE Menu: `WINPE-MENU.cmd`

Save this as:

```text
C:\ImageBuild\UsbContent\Imaging\WINPE-MENU.cmd
```

```cmd
@echo off
setlocal EnableExtensions

title Windows WIM Deployment Menu
color 1F

set "IMAGEROOT=%~d0"
set "LOGDIR=%IMAGEROOT%\Logs"
if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"

call :log "WINPE-MENU started from %~f0"

:menu
cls
echo ============================================================
echo  Windows WIM Deployment Menu
echo ============================================================
echo.
echo  D  Deploy local CustomBase.wim to this computer
echo  S  Show disks and volumes
echo  L  Load storage/network/input drivers from USB
echo  P  Open command prompt
echo  R  Reboot
echo.
echo Local image:
echo   %IMAGEROOT%\Images\CustomBase.wim
echo.
echo Use D only on a target computer you intend to erase.
echo.
set "MENUCHOICE="
set /P "MENUCHOICE=Choose [D,S,L,P,R]: "
set "MENUCHOICE=%MENUCHOICE:~0,1%"
call :log "Menu choice accepted: %MENUCHOICE%"

if /I "%MENUCHOICE%"=="D" goto deploy
if /I "%MENUCHOICE%"=="S" goto disks
if /I "%MENUCHOICE%"=="L" goto drivers
if /I "%MENUCHOICE%"=="P" goto shell
if /I "%MENUCHOICE%"=="R" goto reboot

echo.
echo Invalid choice: %MENUCHOICE%
pause
goto menu

:deploy
call :runlogged "DEPLOY-WIM-LOCAL.cmd"
pause
goto menu

:disks
call :runlogged "SHOW-DISKS.cmd"
pause
goto menu

:drivers
call :runlogged "LOAD-DRIVERS.cmd"
pause
goto menu

:shell
call :log "Opening command prompt."
cmd
goto menu

:reboot
call :log "Reboot selected."
wpeutil reboot
exit /b 0

:runlogged
set "RUNSCRIPT=%~1"
>> "%IMAGING_LOG%" echo.
>> "%IMAGING_LOG%" echo ============================================================
>> "%IMAGING_LOG%" echo Begin %RUNSCRIPT%: %DATE% %TIME%
>> "%IMAGING_LOG%" echo ============================================================
call "%~dp0%RUNSCRIPT%"
set "RUNRC=%ERRORLEVEL%"
>> "%IMAGING_LOG%" echo ============================================================
>> "%IMAGING_LOG%" echo End %RUNSCRIPT%: %DATE% %TIME% ExitCode=%RUNRC%
>> "%IMAGING_LOG%" echo ============================================================
exit /b %RUNRC%

:log
set "LOGMSG=%~1"
echo [%DATE% %TIME%] %LOGMSG%
if defined IMAGING_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LOG%"
if defined IMAGING_LATEST_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LATEST_LOG%"
exit /b 0
```

### Disk Display Script: `SHOW-DISKS.cmd`

Save this as:

```text
C:\ImageBuild\UsbContent\Imaging\SHOW-DISKS.cmd
```

```cmd
@echo off
setlocal EnableExtensions

set "IMAGEROOT=%~d0"
set "LOGDIR=%IMAGEROOT%\Logs"
if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"

echo.
echo === Disks ===
> "%TEMP%\show-disks-diskpart.txt" echo list disk
diskpart /s "%TEMP%\show-disks-diskpart.txt" > "%TEMP%\show-disks-output.txt" 2>&1
type "%TEMP%\show-disks-output.txt"
type "%TEMP%\show-disks-output.txt" >> "%IMAGING_LOG%"

echo.
echo === Volumes ===
> "%TEMP%\show-volumes-diskpart.txt" echo list volume
diskpart /s "%TEMP%\show-volumes-diskpart.txt" > "%TEMP%\show-volumes-output.txt" 2>&1
type "%TEMP%\show-volumes-output.txt"
type "%TEMP%\show-volumes-output.txt" >> "%IMAGING_LOG%"

echo.
echo === Driver folders on this USB ===
dir "%IMAGEROOT%\Drivers" /s /b 2>nul
dir "%IMAGEROOT%\Drivers" /s /b >> "%IMAGING_LOG%" 2>&1

del "%TEMP%\show-disks-diskpart.txt" >nul 2>&1
del "%TEMP%\show-disks-output.txt" >nul 2>&1
del "%TEMP%\show-volumes-diskpart.txt" >nul 2>&1
del "%TEMP%\show-volumes-output.txt" >nul 2>&1
exit /b 0
```

What it does:

- Runs `diskpart list disk` and `list volume`.
- Displays the output to the technician.
- Copies the output to the USB log.
- Lists staged driver folders so the technician can confirm drivers are present.

### Driver Load Script: `LOAD-DRIVERS.cmd`

Save this as:

```text
C:\ImageBuild\UsbContent\Imaging\LOAD-DRIVERS.cmd
```

```cmd
@echo off
setlocal EnableExtensions

set "IMAGEROOT=%~d0"
set "LOGDIR=%IMAGEROOT%\Logs"
if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"

echo.
echo Loading drivers from:
echo   %IMAGEROOT%\Drivers
echo.
echo [%DATE% %TIME%] Loading drivers from %IMAGEROOT%\Drivers>>"%IMAGING_LOG%"

for %%G in (Storage Network Input Platform) do (
    if exist "%IMAGEROOT%\Drivers\%%G" (
        echo.
        echo --- %%G drivers ---
        echo ----- %%G drivers ----- >> "%IMAGING_LOG%"
        for /R "%IMAGEROOT%\Drivers\%%G" %%F in (*.inf) do (
            echo drvload "%%F"
            echo drvload "%%F" >> "%IMAGING_LOG%"
            drvload "%%F" > "%TEMP%\drvload-output.txt" 2>&1
            type "%TEMP%\drvload-output.txt"
            type "%TEMP%\drvload-output.txt" >> "%IMAGING_LOG%"
            del "%TEMP%\drvload-output.txt" >nul 2>&1
        )
    )
)

echo.
echo Rescanning disks...
> "%TEMP%\driver-rescan.txt" echo rescan
diskpart /s "%TEMP%\driver-rescan.txt" > "%TEMP%\driver-rescan-output.txt" 2>&1
type "%TEMP%\driver-rescan-output.txt"
type "%TEMP%\driver-rescan-output.txt" >> "%IMAGING_LOG%"

del "%TEMP%\driver-rescan.txt" >nul 2>&1
del "%TEMP%\driver-rescan-output.txt" >nul 2>&1

echo.
echo Driver load pass complete.
echo [%DATE% %TIME%] Driver load pass complete.>>"%IMAGING_LOG%"
exit /b 0
```

What it does:

- Recursively finds `.inf` files under storage, network, input, and platform driver folders.
- Loads them into the running WinPE session with `drvload`.
- Rescans disks so newly loaded storage drivers can expose the internal SSD.

### Deployment Script: `DEPLOY-WIM-LOCAL.cmd`

Save this as:

```text
C:\ImageBuild\UsbContent\Imaging\DEPLOY-WIM-LOCAL.cmd
```

```cmd
@echo off
setlocal EnableExtensions

title Deploy CustomBase WIM
color 1F

set "IMAGEROOT=%~d0"
set "IMAGEFILE=%IMAGEROOT%\Images\CustomBase.wim"
set "DRIVERROOT=%IMAGEROOT%\Drivers"
set "POSTSETUPSRC=%IMAGEROOT%\PostSetup"
set "INSTALLERSRC=%IMAGEROOT%\Installers"
set "UNATTENDSRC=%~dp0unattend\Unattend.xml"
set "POSTSETUPDEST=W:\ProgramData\ImageBuild\PostSetup"
set "LOGDIR=%IMAGEROOT%\Logs"

if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"
set "DEPLOYLOG=%LOGDIR%\Deploy-WIM.log"

call :log "DEPLOY-WIM-LOCAL started from %~f0"

if not exist "%IMAGEFILE%" (
    echo ERROR: Image not found:
    echo   %IMAGEFILE%
    call :log "ERROR: Image not found: %IMAGEFILE%"
    exit /b 2
)

echo.
echo Deploy local CustomBase.wim to this computer
echo.
echo Image:
echo   %IMAGEFILE%
echo.
echo Driver root:
echo   %DRIVERROOT%
echo.

call :stage "1/7" "Loading WinPE drivers"
call "%~dp0LOAD-DRIVERS.cmd"

echo.
call :stage "2/7" "Showing disks and selecting target"
echo Review the disks below. Choose the INTERNAL SSD, not the USB drive.
call "%~dp0SHOW-DISKS.cmd"

echo.
set /P "TARGETDISK=Physical disk number to ERASE and deploy to: "
if "%TARGETDISK%"=="" (
    echo No disk selected.
    call :log "No disk selected."
    exit /b 3
)

echo.
echo This will ERASE PhysicalDrive%TARGETDISK% completely.
echo Do NOT continue if this is the USB drive.
echo.
set /P "CONFIRM=Type ERASE %TARGETDISK% to confirm deploy: "
if /I not "%CONFIRM%"=="ERASE %TARGETDISK%" (
    echo Confirmation did not match. Aborting.
    call :log "Deploy confirmation failed for disk %TARGETDISK%."
    exit /b 4
)

call :log "Confirmed deploy to PhysicalDrive%TARGETDISK%."

set "DPSCRIPT=%TEMP%\deploy-wim-partition.txt"
> "%DPSCRIPT%" echo select disk %TARGETDISK%
>> "%DPSCRIPT%" echo clean
>> "%DPSCRIPT%" echo convert gpt
>> "%DPSCRIPT%" echo create partition efi size=384
>> "%DPSCRIPT%" echo format quick fs=fat32 label="System"
>> "%DPSCRIPT%" echo assign letter=S
>> "%DPSCRIPT%" echo create partition msr size=128
>> "%DPSCRIPT%" echo create partition primary
>> "%DPSCRIPT%" echo format quick fs=ntfs label="Windows"
>> "%DPSCRIPT%" echo assign letter=W
>> "%DPSCRIPT%" echo list volume
>> "%DPSCRIPT%" echo exit

echo.
call :stage "3/7" "Partitioning target disk"
call :runshow "diskpart partition target" "diskpart /s ""%DPSCRIPT%"""
if errorlevel 1 exit /b 10

if not exist "W:\" (
    echo ERROR: W:\ was not assigned to the Windows partition.
    call :log "ERROR: W:\ was not assigned after partitioning."
    exit /b 11
)

if not exist "S:\" (
    echo ERROR: S:\ was not assigned to the EFI partition.
    call :log "ERROR: S:\ was not assigned after partitioning."
    exit /b 12
)

echo.
call :stage "4/7" "Applying Windows image. This can take a while."
call :runshow "DISM Apply-Image" "dism /Apply-Image /ImageFile:""%IMAGEFILE%"" /Index:1 /ApplyDir:W:\ /CheckIntegrity /LogPath:""%LOGDIR%\DISM-Apply-WIM.log"""
if errorlevel 1 exit /b 20

if exist "%DRIVERROOT%" (
    echo.
    call :stage "5/7" "Injecting drivers into deployed Windows"
    call :runshow "DISM Add-Driver" "dism /Image:W:\ /Add-Driver /Driver:""%DRIVERROOT%"" /Recurse /LogPath:""%LOGDIR%\DISM-Add-Drivers.log"""
    if errorlevel 1 exit /b 21
) else (
    call :stage "5/7" "No staged driver folder found; skipping offline driver injection"
)

echo.
call :stage "6/7" "Staging post-setup files"
call :stagepostsetup
if errorlevel 1 exit /b 25

echo.
call :stage "7/7" "Creating UEFI boot files"
call :runshow "BCDBoot" "bcdboot W:\Windows /s S: /f UEFI"
if errorlevel 1 exit /b 30

call :runshow "BCD timeout" "bcdedit /store S:\EFI\Microsoft\Boot\BCD /timeout 0"

echo.
echo ============================================================
echo Deploy completed successfully.
echo Remove the USB when the computer starts rebooting.
echo ============================================================
call :log "Deploy completed successfully. Rebooting in 15 seconds."
timeout /t 15
wpeutil reboot
exit /b 0

:stagepostsetup
if not exist "%UNATTENDSRC%" (
    echo ERROR: Unattend file not found:
    echo   %UNATTENDSRC%
    call :log "ERROR: Unattend file not found: %UNATTENDSRC%"
    exit /b 1
)

if not exist "%POSTSETUPSRC%" (
    echo ERROR: PostSetup folder not found:
    echo   %POSTSETUPSRC%
    call :log "ERROR: PostSetup folder not found: %POSTSETUPSRC%"
    exit /b 2
)

if not exist "%POSTSETUPDEST%" md "%POSTSETUPDEST%"
if not exist "W:\Windows\Panther" md "W:\Windows\Panther"

call :log "Copying postsetup scripts from %POSTSETUPSRC% to %POSTSETUPDEST%."
robocopy "%POSTSETUPSRC%" "%POSTSETUPDEST%" /MIR /R:2 /W:1 /NFL /NDL /NP > "%TEMP%\robocopy-postsetup-output.txt" 2>&1
set "ROBORC=%ERRORLEVEL%"
type "%TEMP%\robocopy-postsetup-output.txt"
type "%TEMP%\robocopy-postsetup-output.txt" >> "%DEPLOYLOG%"
type "%TEMP%\robocopy-postsetup-output.txt" >> "%IMAGING_LOG%"
del "%TEMP%\robocopy-postsetup-output.txt" >nul 2>&1
if %ROBORC% GTR 7 (
    call :log "ERROR: Robocopy PostSetup failed with exit code %ROBORC%."
    exit /b 3
)

if exist "%INSTALLERSRC%" (
    call :log "Copying installers from %INSTALLERSRC% to %POSTSETUPDEST%\Installers."
    if not exist "%POSTSETUPDEST%\Installers" md "%POSTSETUPDEST%\Installers"
    robocopy "%INSTALLERSRC%" "%POSTSETUPDEST%\Installers" /E /R:2 /W:1 /NFL /NDL /NP > "%TEMP%\robocopy-installers-output.txt" 2>&1
    set "ROBORC=%ERRORLEVEL%"
    type "%TEMP%\robocopy-installers-output.txt"
    type "%TEMP%\robocopy-installers-output.txt" >> "%DEPLOYLOG%"
    type "%TEMP%\robocopy-installers-output.txt" >> "%IMAGING_LOG%"
    del "%TEMP%\robocopy-installers-output.txt" >nul 2>&1
    if %ROBORC% GTR 7 (
        call :log "ERROR: Robocopy Installers failed with exit code %ROBORC%."
        exit /b 4
    )
)

copy /Y "%UNATTENDSRC%" "W:\Windows\Panther\Unattend.xml" > "%TEMP%\copy-unattend-output.txt" 2>&1
set "COPYRC=%ERRORLEVEL%"
type "%TEMP%\copy-unattend-output.txt"
type "%TEMP%\copy-unattend-output.txt" >> "%DEPLOYLOG%"
type "%TEMP%\copy-unattend-output.txt" >> "%IMAGING_LOG%"
del "%TEMP%\copy-unattend-output.txt" >nul 2>&1
if not "%COPYRC%"=="0" (
    call :log "ERROR: Failed to copy unattend file."
    exit /b 5
)

call :log "Post-setup automation staged successfully."
exit /b 0

:runshow
set "RUNLABEL=%~1"
set "RUNCMD=%~2"
call :log "Starting: %RUNLABEL%"
echo ----- %RUNLABEL% ----- > "%TEMP%\deploy-run-output.txt"
%RUNCMD% >> "%TEMP%\deploy-run-output.txt" 2>&1
set "RUNRC=%ERRORLEVEL%"
type "%TEMP%\deploy-run-output.txt"
type "%TEMP%\deploy-run-output.txt" >> "%DEPLOYLOG%"
type "%TEMP%\deploy-run-output.txt" >> "%IMAGING_LOG%"
del "%TEMP%\deploy-run-output.txt" >nul 2>&1
call :log "Finished: %RUNLABEL% ExitCode=%RUNRC%"
exit /b %RUNRC%

:stage
set "STAGENUM=%~1"
set "STAGEMSG=%~2"
echo.
echo ============================================================
echo  [%STAGENUM%] %STAGEMSG%
echo ============================================================
call :log "STAGE [%STAGENUM%] %STAGEMSG%"
exit /b 0

:log
set "LOGMSG=%~1"
echo [%DATE% %TIME%] %LOGMSG%
echo [%DATE% %TIME%] %LOGMSG%>>"%DEPLOYLOG%"
if defined IMAGING_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LOG%"
if defined IMAGING_LATEST_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LATEST_LOG%"
exit /b 0
```

What the deployment script does:

- Displays numbered stage banners so the technician can see progress.
- Locates `CustomBase.wim` on the USB's image partition.
- Loads drivers into the running WinPE session.
- Shows disk and volume information before destructive action.
- Requires the technician to type `ERASE <disk number>`.
- Uses DiskPart to wipe the target disk and create a modern UEFI/GPT layout:
  - EFI System Partition, FAT32, assigned `S:`.
  - Microsoft Reserved Partition.
  - Windows partition, NTFS, assigned `W:`.
- Applies the WIM to `W:\` with DISM.
- Injects staged drivers into offline Windows with DISM.
- Copies post-setup scripts and installers into `C:\ProgramData\ImageBuild\PostSetup`.
- Copies `Unattend.xml` to `W:\Windows\Panther\Unattend.xml`.
- Runs `bcdboot W:\Windows /s S: /f UEFI` to create boot files.
- Reboots.

### Verify Required Files Before Building the USB

Before moving to USB creation, verify the required files exist in their final build locations:

```powershell
$requiredFiles = @(
  "C:\ImageBuild\Images\CustomBase.wim",
  "C:\ImageBuild\UsbContent\Imaging\unattend\Unattend.xml",
  "C:\ImageBuild\PostSetup\PostOobe-System.ps1",
  "C:\ImageBuild\PostSetup\PostOobe-User.ps1",
  "C:\ImageBuild\Scripts\Startnet.cmd",
  "C:\ImageBuild\UsbContent\Imaging\WINPE-MENU.cmd",
  "C:\ImageBuild\UsbContent\Imaging\SHOW-DISKS.cmd",
  "C:\ImageBuild\UsbContent\Imaging\LOAD-DRIVERS.cmd",
  "C:\ImageBuild\UsbContent\Imaging\DEPLOY-WIM-LOCAL.cmd"
)

$requiredFiles | ForEach-Object {
  [pscustomobject]@{
    Path = $_
    Exists = Test-Path -LiteralPath $_
  }
}
```

Do not build the USB until every required item returns `True`.

## Phase 9: Build the Custom WinPE USB

### USB Build Script: `Build-CustomWinPEUsb.ps1`

Save this as:

```text
C:\ImageBuild\Scripts\Build-CustomWinPEUsb.ps1
```

Run it from an elevated PowerShell prompt. Use `-Repartition` only when you are ready to erase the USB.

```powershell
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
```

Choose one USB build method.

#### Method 1: Build a fresh USB and repartition it

Use this method when the USB can be erased.

```powershell
Get-Disk | Format-Table Number, FriendlyName, BusType, Size

Set-ExecutionPolicy -Scope Process Bypass
C:\ImageBuild\Scripts\Build-CustomWinPEUsb.ps1 -DiskNumber 1 -Repartition
```

#### Method 2: Refresh an already partitioned USB

Use this method only when the USB already has the required FAT32 `WINPE` partition and NTFS `Images` partition.

```powershell
C:\ImageBuild\Scripts\Build-CustomWinPEUsb.ps1 -DiskNumber 1
```

What the USB build script does:

- Verifies it is running elevated.
- Verifies the selected disk reports `BusType` as USB.
- Optionally erases and repartitions the USB.
- Creates a WinPE working folder with `copype`.
- Mounts WinPE `boot.wim`.
- Replaces WinPE startup with your `Startnet.cmd`.
- Injects storage, network, input, and platform drivers into WinPE.
- Commits the WinPE image.
- Copies WinPE files to the FAT32 boot partition.
- Copies the WIM, deployment scripts, unattend file, post-setup scripts, installers, and drivers to the NTFS image partition.
- Writes a short readme and displays final partition information.

## Phase 10: Deploy a Target Computer

### Pre-Deployment Checklist

Before imaging:

- Back up user data.
- Confirm the target can be erased.
- Confirm firmware is set to UEFI boot.
- Confirm Secure Boot policy matches your image.
- Confirm storage mode matches your driver plan.
- Connect AC power.
- Connect wired network if post-setup requires network.
- Insert the imaging USB.

### Boot from USB

Common boot-menu keys:

- Dell: `F12`
- HP: `Esc`, then `F9`
- Lenovo: `F12` or Novo button depending on model
- Microsoft Surface: hold volume down while powering on
- Custom desktops: `F8`, `F11`, `F12`, or firmware-specific boot menu

Choose the UEFI entry for the USB. It may appear as:

```text
UEFI: <USB device name>
```

Do not choose a legacy BIOS entry.

### In WinPE

When the menu appears:

1. Choose `S` to show disks and volumes.
2. Confirm the internal SSD appears.
3. Confirm the USB disk by size and label so you do not erase it.
4. If the internal SSD is missing, choose `L` to load drivers, then choose `S` again.
5. Choose `D` to deploy.
6. Enter the internal physical disk number.
7. Type the exact confirmation, for example `ERASE 0`.
8. Wait for partitioning, WIM apply, driver injection, post-setup staging, and BCDBoot.
9. Leave the USB inserted until the deployment script reports success and starts the reboot.

### When To Remove The USB

Do not remove the USB while WinPE is still applying the image or staging files. The USB must remain inserted through all of these steps:

- Disk partitioning.
- WIM apply.
- Offline driver injection.
- Installer and post-setup script staging.
- `Unattend.xml` copy to `W:\Windows\Panther\Unattend.xml`.
- `bcdboot W:\Windows /s S: /f UEFI`.
- Final deployment success message.

Remove the USB when the deployment script displays the success message and the computer begins rebooting. In practical terms, remove it during the reboot countdown or immediately after the screen goes black for restart. This prevents the target computer from booting back into WinPE instead of booting into the newly applied Windows installation.

If you miss the timing and the computer boots back to the USB menu, remove the USB and reboot the computer again. Do not run deployment a second time unless you intentionally want to erase and reimage the machine.

### After Reboot

On first boot:

- Windows enters the specialize pass.
- Windows consumes `C:\Windows\Panther\Unattend.xml`.
- A unique computer identity is generated.
- OOBE is shown or partially automated depending on unattend.
- The SYSTEM scheduled task is registered.
- Active Setup is registered for users.
- Post-setup scripts run after logon according to the configured triggers.

If the machine restarts for domain join, let it restart. Do not interrupt first boot.

## Phase 11: Post-Deployment Validation

Validate the first target thoroughly before imaging a fleet.

### Boot and Setup

Confirm:

- Windows boots without repair prompts.
- No duplicate or invalid boot entries are visible in firmware.
- OOBE behavior matches design.
- Local staging account policy is correct.
- Hostname policy is correct.
- Time zone and locale are correct.

### Drivers

Check:

```powershell
Get-PnpDevice | Where-Object Status -ne "OK" | Sort-Object Class, FriendlyName
```

Open Device Manager and confirm there are no critical unknown devices.

Run a Windows Update driver pass before final validation:

1. Open `Settings > Windows Update`.
2. Select `Check for updates`.
3. Install available quality updates and driver updates.
4. Open `Advanced options > Optional updates`.
5. Install relevant driver updates if Windows offers them.
6. Reboot.
7. Repeat Windows Update until no required updates remain.
8. Recheck Device Manager.

If wired or wireless networking is unavailable after first boot, use the troubleshooting section `Network Is Not Ready After First Boot` before expecting Windows Update, domain join, or post-setup tasks to succeed.

Test:

- Storage.
- Keyboard and touchpad.
- Wired network.
- Wi-Fi.
- Display.
- Audio.
- Camera.
- Docking station.
- Sleep/resume.
- Reboot.

### Applications

Confirm:

- Machine-wide apps launch.
- Per-user apps install for a new user.
- Provisioned MSIX/AppX apps appear for new users.
- Identity-sensitive agents enroll only once and show a unique device in the vendor console.
- Post-setup logs show success.

Logs:

```text
C:\ProgramData\ImageBuild\Logs
C:\ProgramData\ImageBuild\Markers
```

USB logs:

```text
<Images partition>:\Logs\WinPE-Latest.log
<Images partition>:\Logs\WinPE-Session.log
<Images partition>:\Logs\Deploy-WIM.log
<Images partition>:\Logs\DISM-Apply-WIM.log
<Images partition>:\Logs\DISM-Add-Drivers.log
```

### Active Directory Join

Confirm the computer is domain joined:

```powershell
Get-ComputerInfo | Select-Object CsDomain, CsPartOfDomain
Test-ComputerSecureChannel -Verbose
```

### Activation and Security

Check activation:

```cmd
slmgr /xpr
```

Check BitLocker:

```powershell
manage-bde -status
```

Enable BitLocker only after:

- The computer has its final identity.
- Recovery key escrow to AD DS is working.
- Firmware settings are final.
- Required preboot input devices work.

### Image Integrity

Record the deployed WIM hash:

```powershell
Get-FileHash "I:\Images\CustomBase.wim" -Algorithm SHA256
```

Keep an image release record:

```text
Image name:
Windows edition:
Windows release/build:
Capture date:
Captured by:
Source VM:
WIM SHA256:
Included apps:
Driver pack version:
Known target models:
Post-setup version:
Validation device serial:
Validation result:
```

## Driver Injection Guidance

Inject drivers in two places:

1. WinPE `boot.wim`, so the deployment environment can see the SSD, network, keyboard, and touchpad.
2. Offline deployed Windows, so first boot has storage and basic platform support.

WinPE injection command pattern:

```cmd
dism /Image:"C:\ImageBuild\WinPE\WinPE_amd64\mount" /Add-Driver /Driver:"C:\ImageBuild\Drivers\Storage" /Recurse
```

Offline Windows injection command pattern after applying WIM:

```cmd
dism /Image:W:\ /Add-Driver /Driver:"I:\Drivers" /Recurse
```

Manual WinPE driver load pattern:

```cmd
drvload I:\Drivers\Storage\VendorStorageDriver\driver.inf
diskpart
rescan
list disk
exit
```

When driver injection might be necessary:

- WinPE shows only the USB disk and not the internal SSD.
- WinPE has no network adapter.
- The keyboard, touchpad, or touchscreen does not work in WinPE.
- Windows first boot fails with inaccessible boot device.
- Device Manager shows unknown storage, chipset, input, or network devices immediately after deployment.

Driver hygiene:

- Prefer vendor enterprise driver packs.
- Keep driver versions tied to the image release.
- Do not dump years of unrelated drivers into WinPE; it slows boot and increases risk.
- Keep storage drivers precise.
- Use separate driver folders per hardware model if your fleet is mixed.

## OOBE and Answer File Configuration Details

Common settings:

```xml
<ComputerName>*</ComputerName>
```

Generates a random computer name. Use a post-setup rename process if you require asset-tag naming.

```xml
<TimeZone>Eastern Standard Time</TimeZone>
```

Sets the Windows timezone. Replace with your required timezone ID.

```xml
<HideEULAPage>true</HideEULAPage>
<HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
<HideOnlineAccountScreens>true</HideOnlineAccountScreens>
<HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
```

Hides OOBE pages when supported and when Windows has enough information to proceed.

```xml
<ProtectYourPC>3</ProtectYourPC>
```

Suppresses the automatic protection prompt. Confirm this aligns with current Windows policy and your security baseline.

Post-setup commands:

```xml
<RunSynchronousCommand>
  <Order>1</Order>
  <Path>cmd.exe /c schtasks.exe /Create ...</Path>
</RunSynchronousCommand>
```

Runs during specialize, before OOBE. Use this to register tasks or place durable configuration. Keep commands short and log heavily.

Active Setup command:

```cmd
reg.exe add "HKLM\SOFTWARE\Microsoft\Active Setup\Installed Components\ImageBuild-UserSetup" /v StubPath /t REG_SZ /d "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\ProgramData\ImageBuild\PostSetup\PostOobe-User.ps1" /f
```

Runs once for each user profile at logon. Use it for user-context app installation, not heavy system configuration.

## Operational Maintenance

### Updating the Image

Use this cycle:

1. Start from the previous reference VM only if it was not booted after Sysprep. In most cases, maintain a pre-Sysprep working VM copy or rebuild cleanly.
2. Apply Windows updates.
3. Update apps.
4. Update drivers.
5. Test Sysprep.
6. Capture a new WIM.
7. Build a new USB.
8. Validate on one target.
9. Promote to production.

Avoid repeatedly patching a generalized image unless you have a disciplined servicing process.

### Versioning

Recommended naming:

```text
CustomBase-Win11Pro-24H2-2026-07-07.wim
CustomBase-Win11Ent-25H2-2026-07-07.wim
```

Keep:

- WIM.
- SHA256 hash.
- Capture logs.
- Sysprep logs.
- Driver package version.
- App manifest.
- Unattend file.
- Post-setup scripts.
- USB build logs.

### Security

Treat imaging USB drives as sensitive:

- They may contain local admin passwords, domain join blobs, app installers, VPN clients, management agents, or licensed software.
- Store them locked up.
- Number and track them.
- Rotate or recreate them when secrets change.
- Do not leave writeable production USB media unattended.

Secrets policy:

- Do not hardcode reusable domain admin credentials.
- Avoid plaintext tokens.
- Use per-device offline domain join blobs when possible.
- Rotate any temporary account used during deployment.
- Remove staging accounts if not needed after deployment.

## Troubleshooting

### Log File Reference

Use this section when a deployment fails and you need to decide which log to inspect first.

#### USB WinPE Logs

These logs live on the USB `Images` partition under:

```text
<Images partition>:\Logs
```

- `WinPE-Latest.log` - latest WinPE boot session. Start here when the USB boots but the menu behaves unexpectedly. It records WinPE startup, `wpeinit`, the detected imaging root, and the menu path that was launched.
- `WinPE-Session.log` - cumulative WinPE session history. Use this to see which menu actions were selected across multiple boots, when each script started and ended, and what exit code each script returned.
- `Deploy-WIM.log` - main deployment log. Use this when imaging fails after choosing deploy. It contains DiskPart output, DISM apply output, offline driver injection output, Robocopy output, unattend-copy output, BCDBoot output, and stage start/end messages.
- `DISM-Apply-WIM.log` - detailed DISM image-apply log. Use this when `DISM /Apply-Image` fails, stalls, reports corruption, or exits with a DISM error code.
- `DISM-Add-Drivers.log` - detailed DISM offline driver injection log. Use this when first boot fails with storage/network driver symptoms or when DISM reports driver package errors.

#### Target Windows Logs

These logs live on the deployed Windows installation after first boot:

```text
C:\ProgramData\ImageBuild\Logs
C:\ProgramData\ImageBuild\Markers
C:\Windows\Panther
C:\Windows\debug
```

- `C:\ProgramData\ImageBuild\Logs\PostOobe-System.log` - SYSTEM post-setup task log. Use this for machine-context tasks such as domain join, RMM/EDR installation, network readiness checks, and post-setup retries.
- `C:\ProgramData\ImageBuild\Logs\PostOobe-User.log` - per-user post-setup log. Use this when user-context apps do not install or Active Setup/RunOnce retry behavior needs review.
- `C:\ProgramData\ImageBuild\Markers` - marker files that show which post-setup actions already ran. Use this to determine whether a task skipped because it believed it had already completed.
- `C:\Windows\Panther\setupact.log` - Windows setup activity log. Use this for specialize/OOBE processing, unattend handling, and first-boot setup behavior.
- `C:\Windows\Panther\setuperr.log` - Windows setup error log. Use this when OOBE, specialize, or setup processing fails.
- `C:\Windows\debug\netsetup.log` - Active Directory domain join log. Use this when domain join fails, lands in the wrong OU, cannot contact a domain controller, or rejects the delegated join account.

#### Offline Logs From WinPE

If Windows does not boot, you can inspect the deployed Windows partition from WinPE. In this guide, the deployment script assigns the Windows partition as `W:` during imaging.

Useful offline paths:

```text
W:\Windows\Panther\setupact.log
W:\Windows\Panther\setuperr.log
W:\Windows\System32\Sysprep\Panther\setupact.log
W:\Windows\System32\Sysprep\Panther\setuperr.log
W:\Windows\debug\netsetup.log
```

Use the Sysprep Panther logs when capture or first boot behavior suggests the reference VM was not generalized correctly.

#### Suggested Troubleshooting Order

1. If WinPE did not find the menu, check `WinPE-Latest.log`.
2. If the wrong menu action ran or a script returned an error, check `WinPE-Session.log`.
3. If imaging failed during partitioning, WIM apply, driver injection, staging, or boot-file creation, check `Deploy-WIM.log`.
4. If DISM apply failed, check `DISM-Apply-WIM.log`.
5. If driver injection failed or first boot cannot see hardware, check `DISM-Add-Drivers.log`.
6. If Windows boots but post-setup tasks fail, check `PostOobe-System.log` and `PostOobe-User.log`.
7. If domain join fails, check `C:\Windows\debug\netsetup.log`.
8. If OOBE or specialize fails, check `C:\Windows\Panther\setupact.log` and `setuperr.log`.

### Hyper-V Enablement Problems

If Hyper-V does not appear in Windows Features:

- Confirm the Windows edition is Windows 11 Pro or Enterprise.
- Confirm the device is not running an unsupported edition.
- Confirm all pending Windows updates and restarts are complete.

If Hyper-V installs but VMs do not start:

- Confirm virtualization is enabled in firmware.
- Check whether another virtualization platform or security product is controlling virtualization.
- Run `systeminfo.exe` again and review the Hyper-V requirement lines.
- Confirm the Hyper-V services are present:

```powershell
Get-Service vmms, vmcompute -ErrorAction SilentlyContinue
```

If third-party virtualization tools such as VMware Workstation or VirtualBox behave differently after enabling Hyper-V, review the vendor's compatibility notes. Hyper-V and virtualization-based security features can change how other hypervisors run.

### Default Switch Is Missing Or Unsuitable

The normal path is to use Hyper-V's `Default Switch`. If it is missing, verify Hyper-V is installed correctly and restart the technician PC.

Check switches from an elevated PowerShell window:

```powershell
Get-VMSwitch | Format-Table Name, SwitchType, NetAdapterInterfaceDescription
```

If the VM needs to behave like a normal device on the physical LAN, receive LAN DHCP directly, or access LAN-only resources in a predictable way, create an external switch:

```powershell
Get-NetAdapter | Where-Object Status -eq "Up" | Format-Table Name, InterfaceDescription

New-VMSwitch `
  -Name "ExternalSwitch" `
  -NetAdapterName "Ethernet" `
  -AllowManagementOS $true
```

Replace `Ethernet` with the adapter name from `Get-NetAdapter`.

If you do not want the VM bridged directly to the physical network, use an internal or NAT-based switch instead. A NAT switch keeps the VM behind the technician PC while still allowing outbound access when configured correctly.

### WinPE Does Not Boot

Check:

- USB was booted in UEFI mode.
- FAT32 `WINPE` partition exists.
- `\EFI\Boot\bootx64.efi` exists on the boot partition.
- Secure Boot allows the WinPE boot files.
- USB drive is healthy.

Rebuild the USB if needed.

### Internal SSD Is Missing in WinPE

Likely causes:

- Missing storage controller driver.
- Firmware storage mode changed from the expected mode.
- Driver package is an installer and was not extracted to `.inf` files.

Actions:

1. Choose `L` in the menu to load drivers.
2. Choose `S` to show disks again.
3. If still missing, check vendor storage mode and driver version.
4. Add the correct storage driver to `C:\ImageBuild\Drivers\Storage`.
5. Rebuild the USB.

### DISM Apply Fails

Check:

- WIM exists at `<USB Images partition>:\Images\CustomBase.wim`.
- USB image partition is NTFS and healthy.
- Target Windows partition `W:` exists and has enough space.
- WIM hash matches the release record.
- Logs under `<USB Images partition>:\Logs`.

### First Boot Fails

Check:

- Storage drivers were injected into offline Windows.
- `bcdboot W:\Windows /s S: /f UEFI` succeeded.
- Firmware is UEFI, not legacy BIOS.
- Secure Boot policy matches the Windows boot files.
- The image was captured only after successful Sysprep shutdown.

Offline logs to inspect from WinPE:

```text
W:\Windows\Panther
W:\Windows\System32\Sysprep\Panther
W:\Windows\debug\netsetup.log
```

### Network Is Not Ready After First Boot

Some post-setup tasks require networking. Examples include online Active Directory join, RMM/EDR enrollment, software downloads, and Windows Update. Networking can be unavailable after first boot for two common reasons:

- Windows has not received DHCP settings yet.
- The network driver was not available after Windows booted.

The `PostOobe-System.ps1` template waits for network availability before running network-dependent work. If networking is still unavailable after the retry window, the script exits without deleting its scheduled task. That means it can run again at the next logon after networking is fixed.

If the network is only slow:

1. Wait a few minutes at the desktop or OOBE completion screen.
2. Confirm network status from Windows.
3. Reboot or sign out and sign back in so the SYSTEM post-setup task runs again.
4. Optionally run the task manually from an elevated prompt:

```cmd
schtasks.exe /Run /TN "ImageBuild\PostSetup-System"
```

If no network adapter works:

1. Reinsert the imaging USB after Windows has booted.
2. Identify the USB drive letter in File Explorer or Disk Management.
3. Install network drivers from the USB `Drivers\Network` folder.

Example from an elevated PowerShell window, replacing `E:` with the USB `Images` partition letter:

```powershell
pnputil.exe /add-driver "E:\Drivers\Network\*.inf" /subdirs /install
```

If the target uses a USB-C dock or USB Ethernet adapter, also check the USB `Drivers\Input`, `Drivers\Platform`, or vendor dock driver folders if the network adapter depends on those packages.

After networking works:

1. Reboot.
2. Confirm the post-setup task runs or run it manually.
3. Run Windows Update.
4. Recheck Device Manager.
5. Confirm Active Directory join and post-setup logs.

### Active Directory Join Fails

Check the domain join log on the deployed computer:

```text
C:\Windows\debug\netsetup.log
```

Also check post-setup automation logs:

```text
C:\ProgramData\ImageBuild\Logs\PostOobe-System.log
C:\ProgramData\ImageBuild\Markers
```

Common causes:

- Network was not available when the SYSTEM post-setup task ran.
- DNS did not resolve the Active Directory domain.
- The delegated join account password was wrong, expired, disabled, or rotated.
- The delegated join account lacked permission to create or reuse the computer object in the target OU.
- The target OU path in `DomainJoin.json` was incorrect.
- A computer object with the same name already existed and could not be reused by the delegated account.

### Sysprep Fails

Common causes:

- Per-user Store apps installed but not provisioned for all users.
- Pending reboot.
- Windows Update in progress.
- Domain membership not cleaned up.
- Apps or services blocking generalization.

Check inside the reference VM:

```text
C:\Windows\System32\Sysprep\Panther\setuperr.log
C:\Windows\System32\Sysprep\Panther\setupact.log
```

Fix the root cause, reboot into Audit Mode if needed, and rerun Sysprep.

### Post-Setup Does Not Run

Check:

```powershell
Get-ScheduledTask -TaskPath "\ImageBuild\" -ErrorAction SilentlyContinue
Get-Content C:\ProgramData\ImageBuild\Logs\PostOobe-System.log -ErrorAction SilentlyContinue
Get-Content C:\ProgramData\ImageBuild\Logs\PostOobe-User.log -ErrorAction SilentlyContinue
```

Confirm files exist:

```text
C:\ProgramData\ImageBuild\PostSetup\PostOobe-System.ps1
C:\ProgramData\ImageBuild\PostSetup\PostOobe-User.ps1
C:\Windows\Panther\Unattend.xml
```

Check setup logs:

```text
C:\Windows\Panther\setupact.log
C:\Windows\Panther\setuperr.log
```

## Official References

- [Microsoft Software Download hub](https://www.microsoft.com/en-us/software-download)
- [Download Windows 11](https://www.microsoft.com/en-us/software-download/windows11)
- [Evaluate Windows 11 Enterprise](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-11-enterprise)
- [Download and install the Windows ADK](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-install)
- [Download and install Windows ADK patches](https://learn.microsoft.com/en-us/windows-hardware/get-started/adk-servicing)
- [Download Windows PE](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/download-winpe--windows-pe)
- [Create bootable Windows PE media](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/winpe-create-usb-bootable-drive)
- [Boot Windows to Audit Mode or OOBE](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/boot-windows-to-audit-mode-or-oobe)
- [Sysprep overview](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/sysprep--system-preparation--overview)
- [Sysprep command-line options](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/sysprep-command-line-options)
- [Capture and apply Windows using a single WIM](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/capture-and-apply-windows-using-a-single-wim)
- [DISM image management command-line options](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-image-management-command-line-options-s14)
- [Add and remove drivers to an offline Windows image](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/add-and-remove-drivers-to-an-offline-windows-image)
- [DISM app package servicing command-line options](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-app-package--appx-or-appxbundle--servicing-command-line-options)
- [Automate OOBE](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/automate-oobe)
- [Use answer files with Sysprep](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/use-answer-files-with-sysprep)
- [RunSynchronous unattend setting](https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-deployment-runsynchronous)
- [BCDBoot command-line options](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/bcdboot-command-line-options-techref-di)
- [Add-Computer PowerShell reference](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/add-computer)
