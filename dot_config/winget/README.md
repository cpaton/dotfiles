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

WinGet resolves the pinned DSC module automatically. Resolve any validation or
module-discovery errors before applying. Reapply after changing versions; this
is not a continuous background updater.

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
