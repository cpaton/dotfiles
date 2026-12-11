function Get-ScoopState {
    # Scoop export is read-only but loads formatting data on its first call.
    $WhatIfPreference = $false
    $json = scoop export
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not read the Scoop inventory.'
    }
    $json | ConvertFrom-Json
}

function Import-ScoopPackages {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string] $Path = (Join-Path ($env:XDG_CONFIG_HOME ?? (Join-Path $HOME '.config')) 'scoop/packages.json')
    )

    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $true

    $packages = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($null -eq $packages.apps -or $null -eq $packages.buckets) {
        throw "'$Path' must contain apps and buckets arrays."
    }
    if ($packages.apps.Count -eq 0) {
        return
    }

    $state = Get-ScoopState
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $pending = @(
        foreach ($package in $packages.apps) {
            $name = $package.Name
            $bucket = $package.Source
            $version = $package.Version
            if ($name -notmatch '^[a-z0-9][a-z0-9_.-]*$' -or $bucket -notmatch '^[a-z0-9][a-z0-9_.-]*$' -or
                $version -notmatch '^[a-z0-9][a-z0-9_.+-]*$' -or $version -in 'latest', 'current', 'nightly') {
                throw "Each app in '$Path' needs a Scoop package name, a bucket name, and an exact version."
            }
            if (-not $seen.Add($name)) {
                throw "Package '$name' is listed more than once in '$Path'."
            }
            if ($bucket -notin $packages.buckets.Name) {
                throw "Package '$name' uses bucket '$bucket', which is not declared in '$Path'."
            }
            if (($package.Info -split ', ') -match '^(Global install|Held package|32bit|64bit|arm64)$') {
                throw "Package '$name' has Scoop export flags that this per-user import does not support: $($package.Info)."
            }

            $installed = @($state.apps | Where-Object Name -eq $name)
            if ($installed.Count -gt 1 -or $installed.Info -match 'Global install|Install failed') {
                throw "Scoop lists '$name' without a single working per-user install. Resolve it before importing."
            }
            if ($installed.Count -eq 1 -and $installed[0].Version -ceq $version) {
                continue
            }
            if (($installed.Info -split ', ') -match '^(Held package|32bit|64bit|arm64)$') {
                throw "'$name' is held or uses a non-default architecture. Resolve that before switching versions."
            }
            $package
        }
    )

    $requiredBuckets = $packages.buckets | Where-Object { $_.Name -in $packages.apps.Source }
    foreach ($bucket in $requiredBuckets) {
        $registered = $state.buckets | Where-Object Name -eq $bucket.Name
        if ($registered) {
            if (($registered.Source -replace '(\.git)?/?$', '') -ne ($bucket.Source -replace '(\.git)?/?$', '')) {
                throw "Scoop bucket '$($bucket.Name)' points to '$($registered.Source)', expected '$($bucket.Source)'."
            }
        }
        elseif ($PSCmdlet.ShouldProcess($bucket.Name, "Add Scoop bucket from $($bucket.Source)")) {
            scoop bucket add $bucket.Name $bucket.Source
            if ($LASTEXITCODE -ne 0) {
                throw "Could not add Scoop bucket '$($bucket.Name)'."
            }
        }
    }

    foreach ($package in $pending) {
        $spec = "$($package.Source)/$($package.Name)@$($package.Version)"
        $current = $state.apps | Where-Object Name -eq $package.Name
        if ($current.Version -ceq $package.Version) {
            continue
        }
        $operation = if ($current) { "Switch from $($current.Version) with Scoop" } else { 'Install with Scoop' }
        if (-not $PSCmdlet.ShouldProcess($spec, $operation)) {
            continue
        }

        if ($current) {
            $prefix = scoop prefix $package.Name
            if ($LASTEXITCODE -ne 0 -or -not $prefix) {
                throw "Could not find the installation path for '$($package.Name)'."
            }
            $appRoot = (Split-Path -Parent $prefix).TrimEnd('\', '/') + '\'
            $running = Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith($appRoot, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
            if ($running) {
                throw "Close '$($package.Name)' before switching versions."
            }
        }

        scoop install $spec --no-update-scoop
        if ($LASTEXITCODE -ne 0) {
            throw "Scoop could not install '$spec'."
        }
        $state = Get-ScoopState
        $installed = $state.apps | Where-Object Name -eq $package.Name
        if ($current -and $installed.Version -cne $package.Version) {
            # Scoop install skips a version that is already present but inactive.
            scoop reset "$($package.Name)@$($package.Version)"
            if ($LASTEXITCODE -ne 0) {
                throw "Scoop could not switch to '$spec'."
            }
            $state = Get-ScoopState
            $installed = $state.apps | Where-Object Name -eq $package.Name
        }
        if ($installed.Version -cne $package.Version -or $installed.Info -match 'Global install|Install failed') {
            throw "Scoop did not activate '$spec'."
        }
    }
}

function Lock-ScoopPackages {
    <#
    .SYNOPSIS
    Pins existing entries in ~/.config/scoop/packages.json to installed versions.
    .PARAMETER Name
    Optional Scoop app names. With no names, locks every matching per-user app.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string[]] $Name
    )

    $ErrorActionPreference = 'Stop'
    $path = Join-Path $HOME '.config/scoop/packages.json'
    $file = Get-Item -LiteralPath $path -ErrorAction Stop
    $target = $file.ResolveLinkTarget($true) ?? $file

    $state = Get-ScoopState
    $installed = @{}
    foreach ($app in $state.apps) {
        if ($app.Info -notmatch '(^|, )(Global install|Install failed)(, |$)') {
            $installed[$app.Name] = $app.Version
        }
    }

    # Hold write access through replacement to prevent concurrent lock commands
    # from both editing the same snapshot.
    $access = if ($WhatIfPreference) { 'Read' } else { 'ReadWrite' }
    $stream = [IO.File]::Open($path, 'Open', $access, 'Read, Delete')
    try {
        $reader = [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false), $true, 4096, $true)
        try {
            $contents = $reader.ReadToEnd()
            $encoding = $reader.CurrentEncoding
        }
        finally {
            $reader.Dispose()
        }

        $settings = [Newtonsoft.Json.JsonSerializerSettings]@{ DateParseHandling = 'None' }
        $packages = [Newtonsoft.Json.JsonConvert]::DeserializeObject($contents, $settings)
        if ($packages -isnot [Newtonsoft.Json.Linq.JObject] -or
            $packages['apps'] -isnot [Newtonsoft.Json.Linq.JArray]) {
            throw "'$path' must contain an apps array."
        }

        $changes = foreach ($package in $packages['apps']) {
            $appName = [string] $package['Name']
            $previous = [string] $package['Version']
            $version = $installed[$appName]
            if (($Name -and $appName -notin $Name) -or -not $version -or $version -ceq $previous) {
                continue
            }
            if ($version -notmatch '^[a-z0-9][a-z0-9_.+-]*$' -or $version -in 'latest', 'current', 'nightly') {
                Write-Warning "Cannot pin '$appName' to '$version': Scoop did not report an exact version."
                continue
            }
            $package['Version'] = [Newtonsoft.Json.Linq.JValue]::new([string] $version)
            "${appName}: $previous -> $version"
        }
        if (-not $changes -or -not $PSCmdlet.ShouldProcess($path, "Lock Scoop versions ($($changes -join '; '))")) {
            return
        }

        $writer = [IO.StringWriter]::new()
        $writer.NewLine = if ($contents.Contains("`r`n")) { "`r`n" } else { "`n" }
        $jsonWriter = [Newtonsoft.Json.JsonTextWriter]::new($writer)
        $indent = [regex]::Match($contents, '(?m)^[ \t]+(?=")').Value
        if ($indent) {
            $jsonWriter.Formatting = 'Indented'
            $jsonWriter.IndentChar = $indent[0]
            $jsonWriter.Indentation = $indent.Length
        }
        $packages.WriteTo($jsonWriter)
        $updated = $writer.ToString() + [regex]::Match($contents, '\s*\z').Value

        # Replace the target atomically without replacing the home symlink.
        $staged = Join-Path $target.DirectoryName ([IO.Path]::GetRandomFileName())
        try {
            [IO.File]::WriteAllText($staged, $updated, $encoding)
            [IO.File]::Replace($staged, $target.FullName, [NullString]::Value)
        }
        finally {
            [IO.File]::Delete($staged)
        }
        $changes
    }
    finally {
        $stream.Dispose()
    }
}

function Update-ScoopBuckets {
    [CmdletBinding()]
    param()

    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $git) {
        Write-Warning 'Git is unavailable; using local Scoop manifests.'
        return
    }

    # A direct Git pull would leave Scoop's optional search index stale.
    $config = scoop config 6>$null
    if ($config.use_sqlite_cache) {
        Write-Warning "Scoop's SQLite cache is enabled; using local manifests. Scoop's own updater maintains the cache."
        return
    }

    $prefix = scoop prefix scoop 6>$null
    if ($LASTEXITCODE -ne 0 -or -not $prefix) {
        Write-Warning 'Could not locate the Scoop installation; using local manifests.'
        return
    }

    $bucketPath = [IO.Path]::GetFullPath((Join-Path $prefix '../../../buckets'))
    if (-not (Test-Path -LiteralPath $bucketPath -PathType Container)) {
        return
    }

    $PSNativeCommandUseErrorActionPreference = $false
    foreach ($bucket in (Get-ChildItem -LiteralPath $bucketPath -Directory)) {
        if (-not (Test-Path -LiteralPath (Join-Path $bucket.FullName '.git'))) {
            continue
        }

        Write-Verbose "Refreshing Scoop bucket '$($bucket.Name)'."
        $messages = & $git -C $bucket.FullName pull --quiet --ff-only --no-rebase --no-autostash 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Could not refresh Scoop bucket '$($bucket.Name)'; using its local manifests."
            Write-Verbose ($messages -join [Environment]::NewLine)
        }
    }
}

function Get-ScoopStatus {
    <#
    .SYNOPSIS
    Shows the desired, installed, and latest versions of Scoop apps.
    .DESCRIPTION
    Refreshes Git-backed Scoop buckets before listing installed and pinned apps.
    Latest is read from the desired bucket when specified, or from the installed source.
    .PARAMETER SkipUpdate
    Compares against the local manifests without refreshing the buckets.
    #>
    [CmdletBinding()]
    param(
        [string] $Path = (Join-Path ($env:XDG_CONFIG_HOME ?? (Join-Path $HOME '.config')) 'scoop/packages.json'),
        [switch] $SkipUpdate
    )

    $desired = @{}
    if ((Test-Path -LiteralPath $Path) -or $PSBoundParameters.ContainsKey('Path')) {
        $packages = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($packages.apps -isnot [array]) {
            throw "'$Path' must contain an apps array."
        }
        foreach ($package in $packages.apps) {
            $desired[$package.Name] = $package
        }
    }

    $scoop = Get-Command scoop -ErrorAction Stop
    if (-not $SkipUpdate) {
        Update-ScoopBuckets
    }
    if (-not (Get-FormatData -TypeName 'Dotfiles.ScoopStatus')) {
        Update-FormatData -AppendPath (Join-Path $PSScriptRoot 'scoop-status.format.ps1xml')
    }
    $installed = @(& $scoop list 6>$null)
    $globalFlag = '(^|, )Global install(, |$)'
    $perUserNames = @($installed | Where-Object Info -NotMatch $globalFlag | ForEach-Object Name)
    $missing = @(
        foreach ($package in $desired.Values) {
            if ($package.Name -notin $perUserNames) {
                [pscustomobject]@{ Name = $package.Name; Version = $null; Source = $null; Info = '' }
            }
        }
    )

    # Collect all rows before PowerShell sizes the default table.
    $status = foreach ($app in (($installed + $missing) | Sort-Object Name)) {
        $isGlobal = $app.Info -match $globalFlag
        $package = if (-not $isGlobal) { $desired[$app.Name] }
        $source = $package.Source ?? $app.Source
        $latest = $null
        if ($source -and $source -ne '<auto-generated>') {
            $manifest = if ($source -match '^[\w.-]+$') { "$source/$($app.Name)" } else { $source }
            $details = & $scoop info $manifest 6>$null
            if ($LASTEXITCODE -eq 0) {
                $latest = $details.Version -replace '^.* \(Update to (.+) available\)$', '$1'
            }
        }

        [pscustomobject]@{
            PSTypeName = 'Dotfiles.ScoopStatus'
            App        = if ($isGlobal) { "$($app.Name) (global)" } else { $app.Name }
            Desired    = $package.Version
            Installed  = $app.Version
            Latest     = if ($latest) { $latest } else { 'Unavailable' }
        }
    }
    $status
}

New-Alias -Name scoop-outdated -Value Get-ScoopStatus -Force
