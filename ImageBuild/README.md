# ImageBuild Script Bundle

This folder mirrors the working `C:\ImageBuild` layout used by the guide.

To use it on a technician PC:

1. Copy the contents of this `ImageBuild` folder to `C:\ImageBuild`.
2. Put extracted driver `.inf` packages under `C:\ImageBuild\Drivers`.
3. Put optional post-setup installer payloads under `C:\ImageBuild\Installers`.
4. Capture or place `CustomBase.wim` under `C:\ImageBuild\Images`.
5. Review and customize the `.example` files under `C:\ImageBuild\PostSetup`.
6. Rename only the templates you intend to use by removing `.example`.

Do not commit production payloads or secrets:

- WIM files
- application installers
- extracted driver packages
- deployment logs
- Active Directory join credentials
- offline domain join blobs

The repository `.gitignore` is configured to keep those files out of source control.

## Folder Map

- `Scripts` - technician-side scripts for capture and USB creation.
- `PostSetup` - scripts copied into the deployed Windows image and run after first boot/logon.
- `PostSetup\Config` - optional domain join configuration templates.
- `UsbContent\Imaging` - WinPE menu, disk display, driver load, and deployment scripts.
- `UsbContent\Imaging\unattend` - answer file copied into the deployed Windows image.
- `Drivers` - local extracted driver packages, grouped by class.
- `Images` - local captured WIM files.
- `Installers` - local installer payloads copied to the USB for post-setup use.
- `Logs` - local build, capture, USB, and deployment logs.
- `WinPE` - generated WinPE working directory created by the USB build script.
