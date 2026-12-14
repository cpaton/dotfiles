# WinGet configuration

Each `.winget` file declares one tool. Apply only the files for the tools you
want on the current machine.

## Create a configuration

Find the exact package ID, confirm the desired version is available, and check
whether WinGet can find a user-scope installer:

```powershell
winget search --name "Tool name" --source winget
winget show --id Vendor.Tool --exact --source winget --versions
winget show --id Vendor.Tool --exact --source winget --version 1.2.3 --scope user
```

Save one file per tool, such as `tool.winget`, with a single package resource.
Replace the example ID and application version:

```yaml
# yaml-language-server: $schema=https://aka.ms/configuration-dsc-schema/0.2
properties:
  resources:
    - resource: Microsoft.WinGet.DSC/WinGetPackage
      directives:
        description: Install Tool
        module: Microsoft.WinGet.DSC
        version: "1.29.380"
        allowPrerelease: false
        securityContext: current
      settings:
        id: Vendor.Tool
        source: winget
        version: "1.2.3"
        useLatest: false
        ensure: Present
  configurationVersion: 0.2.0
```

- `securityContext: current` runs the resource without requesting elevation up
  front; it does not force a per-user install. Use `elevated` when the chosen
  installer needs administrator rights. A match from `--scope user` can still
  require elevation through its installer or dependencies.
- `settings.version` is the exact application or suite version shown by
  WinGet. `useLatest: false` keeps the file pinned to that release while
  `ensure: Present` declares that the tool should be installed.
- `directives.version` pins the Microsoft.WinGet.DSC PowerShell module;
  `allowPrerelease: false` excludes prerelease modules.
  `configurationVersion: 0.2.0` identifies the YAML schema version.

Update version pins deliberately, including for security releases. The
requested versions must still be available upstream. Applying an older pin
can uninstall and reinstall a newer copy; an existing installation with an
unknown version can also be reinstalled. A configuration pin applies when
the file is run and does not create a `winget pin` that blocks other upgrades.

## Apply to a machine

Requires Windows with WinGet **1.6.2631 or later**, internet access to the WinGet
source and PowerShell Gallery, and permission to approve administrator elevation
for tools that require it. Check WinGet with `winget --version`.

Gpg4win must be installed from an **elevated** (Run as Administrator) shell.
The configuration marks it with `securityContext: elevated`, but if the install
fails partway (e.g. Outlook integration errors) it can leave a ghost entry:
winget reports the package as installed while no files exist on disk, and
neither elevated nor user-scope uninstall succeeds. To recover, remove the
stale registration from a user shell and reinstall elevated:

```powershell
# User shell — clear the ghost
Remove-Item 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Gpg4win' -Force -ErrorAction Ignore
Remove-Item 'HKCU:\SOFTWARE\Gpg4win' -Force -ErrorAction Ignore
Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Kleopatra.lnk" -Force -ErrorAction Ignore

# Elevated shell — reinstall
winget install --id GnuPG.Gpg4win --source winget --accept-package-agreements
```

In PowerShell, change to this folder (in the repo or its synced
`~/.config/winget` location) and run the commands for the file you want:

```powershell
# Validate the configuration and resource discovery.
winget configure validate -f .\tool.winget

# Install/configure the declared software; approve the prompts.
winget configure -f .\tool.winget

# Check whether the machine matches the declared state.
winget configure test -f .\tool.winget
```

WinGet resolves the pinned DSC module automatically, but two issues can
prevent resource discovery on a fresh machine.

### Missing PSDesiredStateConfiguration

`winget configure` runs its own PowerShell host and stores modules in
`%LOCALAPPDATA%\Microsoft\WinGet\Configuration\Modules` (not the standard
PSModulePath). The DSC module uses class-based resources (`[DSCResource()]`
attribute) which require `PSDesiredStateConfiguration` to compile. PowerShell 7
does not ship this module, so on a fresh machine winget will fail with:

> The configuration unit was not in the module as expected.

Pre-populate winget's module directory from PSGallery before applying.
`Save-Module` for `Microsoft.WinGet.DSC` also pulls in its dependency
`Microsoft.WinGet.Client`:

```powershell
$wingetModules = "$env:LOCALAPPDATA\Microsoft\WinGet\Configuration\Modules"
Save-Module -Name PSDesiredStateConfiguration -Path $wingetModules -Repository PSGallery
Save-Module -Name Microsoft.WinGet.DSC -RequiredVersion 1.29.380 -Path $wingetModules -Repository PSGallery
```

### Corporate PowerShell repository

If a corporate PowerShell repository (e.g. a Nexus proxy) is registered
alongside PSGallery, winget may download the DSC module from that source
instead. The module content is typically identical, but without
`PSDesiredStateConfiguration` already in place the resources still won't be
discovered. The `Save-Module` commands above resolve both issues by ensuring
the modules come from PSGallery and the DSC runtime dependency is present.

### Duplicate module locations

Do **not** also install `Microsoft.WinGet.DSC` or `Microsoft.WinGet.Client`
to the standard PSModulePath (e.g. via `Install-Module` or `Save-Module` to
`$env:LOCALAPPDATA\powershell\Modules`). Winget sees both its own module
directory and the standard paths; if the same module version exists in both,
it fails with:

> The module for the configuration unit is available in multiple locations
> with the same version.

Keep the DSC modules only in winget's dedicated directory. If duplicates
already exist, remove them from the standard path:

```powershell
$psModules = "$env:LOCALAPPDATA\powershell\Modules"
Remove-Item "$psModules\Microsoft.WinGet.DSC" -Recurse -Force -ErrorAction Ignore
Remove-Item "$psModules\Microsoft.WinGet.Client" -Recurse -Force -ErrorAction Ignore
```

Resolve any validation or module-discovery errors before applying. Reapply
after changing versions; this is not a continuous background updater.

GPG private keys and password stores are provisioned separately, not by this
configuration.

## Retire a configuration

Remove the `.winget` file when the tool should no longer be managed from this
repo. To uninstall the app itself, first identify the installed entry with
`winget list`, then uninstall it separately. Use the scope of the existing
install and approve elevation if required:

```powershell
winget list --id Vendor.Tool --exact --source winget
winget uninstall --id Vendor.Tool --exact --source winget --scope user
```

WinGet can recognise apps installed by another manager. Verify the installed
copy before uninstalling it during a migration.
