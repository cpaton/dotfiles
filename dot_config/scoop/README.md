# Scoop

`packages.json` is a curated list of per-user Scoop apps. In PowerShell,
preview or apply it with `Import-ScoopPackages`, provided by
[`profile.include.scoop.ps1`](../powershell/profile.include.scoop.ps1):

```powershell
Import-ScoopPackages -Path .\dot_config\scoop\packages.json -WhatIf
Import-ScoopPackages -Path .\dot_config\scoop\packages.json
```

These paths are relative to the repo root. Omit `-Path` to use
`~/.config/scoop/packages.json` (or the equivalent under `XDG_CONFIG_HOME`).

The importer adds any missing buckets referenced by the listed apps. For each
listed app, it installs the exact version if missing, switches to it if a
different version is active, or skips it if the version already matches.
`-WhatIf` previews bucket additions, installs, and switches. Close any app the
preview says will switch versions before applying. Scoop keeps previous
versions and reuses the app's persisted files. Apps and buckets outside the
list are left in place.

Scoop still resolves dependencies and must be able to find the requested
manifest and installer. Use `scoop export` for inventory; ordinary
`scoop import` does not enforce versions for bucket packages.
Gpg4win runs its vendor installer and can prompt for administrator approval.

## 7-Zip extraction and Explorer integration

`packages.json` lists 7-Zip before tools that need it for extraction. If Scoop
was configured to use another copy, run `scoop config use_external_7zip false`
before importing. After installation, register the Explorer context menu for
your user from regular PowerShell:

```powershell
reg import (Join-Path (scoop prefix 7zip) 'install-context.reg')
```

On Windows 11 the menu appears under **Show more options**.
