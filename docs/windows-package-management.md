# Windows package management

Use one package manager per tool. Aim for consistent versions across machines and prefer per-user installs that don't require administrator rights.

When consolidating installs, check Chocolatey alongside mise, WinGet, and Scoop. Compare the installed inventories and run `Get-Command <command> -All` to see which copy the shell uses. WinGet can recognise software installed by another manager, so a WinGet listing alone doesn't establish ownership.

## Check elevation first

Before choosing a manager, ask whether the package can be installed and
maintained from a regular user session while providing the required features.
Prefer that option over one that needs elevation. If WinGet only offers an
elevated installer and Scoop has an equivalent per-user package, choose Scoop.

To check WinGet without installing, run
`winget show --id <package-id> --exact --source winget --scope user`.
“No applicable installer found” means WinGet found no matching user-scope
installer. A match can still request elevation through the installer or a
dependency.

## Package-manager priority

1. **mise** for tools that work through mise on the platforms that need them. Use the shared [mise configuration and lockfiles](../dot_config/mise/) and put optional tools in the appropriate profile.
2. **Scoop, per user** for portable Windows apps and CLI tools. When Scoop and WinGet offer equivalent per-user portable packages, prefer Scoop. The importer restores pinned app versions, and Scoop keeps previous versions and reuses files that the package marks for persistence.
3. **WinGet, per user** when Scoop lacks a suitable package or a vendor installer or Store package provides Windows integration you need, such as Explorer extensions or file associations.
4. **WinGet, elevated** when required features need a machine-wide install, such as a Windows service or system-wide shell integration.

WinGet prefers user scope but can fall back to a machine installer. Use `--scope user` when selecting a package that should install per user. In a WinGet configuration, `securityContext: current` controls how the resource runs; it doesn't enforce the package's install scope.

## Reproducing installs

- **mise:** Check in tool requirements and lockfiles together.
- **WinGet:** Keep one configuration file per tool in [`dot_config/winget/`](../dot_config/winget/). Apply only the files for tools wanted on that machine. Set `version` and `useLatest: false` when exact parity matters, and update those pins deliberately. `winget export --include-versions` is useful for taking an inventory that `winget import` can use, but restoring a version still depends on the source and installer being available.
- **Scoop:** Keep [`packages.json`](../dot_config/scoop/packages.json) as the desired state for listed per-user apps. [`Import-ScoopPackages`](../dot_config/scoop/README.md) adds the buckets those apps need and reconciles their active versions to the listed pins. Ordinary `scoop import` follows the current bucket manifest even when the export includes a `Version` field. For reproducibility beyond app versions, keep a version-specific manifest with its installer URL and checksum.

Both Windows restore workflows pin the listed apps. Dependencies are still
resolved by the package manager, and the required installers or archives must
remain available.
