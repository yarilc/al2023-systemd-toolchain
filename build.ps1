<#
.SYNOPSIS
Builds localhost/al2023-systemd:1.1.0 in the Podman machine's rootless engine
and installs its sandbox toolchain recipe and companion Amazon Linux 2023
split-CDN RPM mirror profile outside the kit (README.md, Operators: Windows
(Podman Machine)).

.DESCRIPTION
Runs the kit's build.sh inside the hull wrappers' Podman machine through
podman machine ssh, as the machine's user, passing --no-mirror --no-register-hint so the image
lands in the machine's rootless storage and al2023-systemd-1.1.0.json is
written to the Windows output directory. Once the build succeeds (or directly
when -MirrorOnly is passed, without needing Podman), the script atomically
writes the companion Amazon Linux 2023 RPM mirror profile on Windows (LF,
UTF-8 without BOM). The machine reaches Windows files through drive letters
only (C:\ is /mnt/c), so the kit and output directory must be on a local drive
letter. The script never changes the sandbox toolchain or mirror libraries: it
prints separate commands to register al2023-systemd and optionally the mirror
profile.

.PARAMETER Arch
Target Linux architecture: x86_64 or aarch64 (default: host architecture;
amd64/x64 and arm64 are normalized).

.PARAMETER Machine
The Podman machine where the sandbox runs (default: $env:HULL_CORE_WINDOWS_MACHINE,
or hull, the machine of the hull wrappers). The build joins the machine lease of
the wrappers: it refuses while another Podman machine runs, starts a stopped
machine, and stops it on exit when no wrapper session or other tool holds it.

.PARAMETER RecipeDir
Where to write al2023-systemd-1.1.0.json and the mirror profile
(default: %LOCALAPPDATA%\al2023-systemd-toolchain).

.PARAMETER MirrorName
Name of the installed mirror profile (default: al2023).

.PARAMETER MirrorDefault
Set "default": true on the installed mirror profile (default: false).

.PARAMETER MirrorOnly
Install only the AL2023 mirror profile on Windows without invoking Podman or
rebuilding the image.

.PARAMETER NoRegisterHint
Omit installed paths and registration commands from the output.
#>
[CmdletBinding()]
param(
    [string]$Arch = '',
    [string]$Machine = '',
    [string]$RecipeDir = '',
    [AllowEmptyString()][string]$MirrorName = 'al2023',
    [switch]$MirrorDefault,
    [switch]$MirrorOnly,
    [switch]$NoRegisterHint
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

$Tool = 'al2023-systemd'
$Version = '1.1.0'
$DefaultMirrorName = 'al2023'
$MaxProfileBytes = 65536
$Wrappers = 'hull-core, hull-amber, hull-cobalt, hull-jade, hull-opal, hull-quartz or hull-slate'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$onWindows = ([IO.Path]::DirectorySeparatorChar -eq '\')

function Exit-Build([string]$Message) {
    [Console]::Error.WriteLine('build.ps1: ' + $Message)
    exit 1
}

function Invoke-PodmanProbe([string[]]$Arguments) {
    # Runs podman.exe with standard input closed and without connection variables, and
    # captures its output: with a console on standard input, machine start can wait for
    # an answer about the default connection.
    foreach ($argument in $Arguments) {
        if ($argument -cnotmatch '^[A-Za-z0-9-][A-Za-z0-9_.=-]*$') { Exit-Build ('unexpected podman argument: ' + $argument) }
    }
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $script:PodmanExe
    $info.Arguments = ($Arguments -join ' ')
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($name in @('CONTAINER_HOST', 'CONTAINER_CONNECTION', 'DOCKER_HOST')) {
        if ($info.EnvironmentVariables.ContainsKey($name)) { $info.EnvironmentVariables.Remove($name) }
    }
    try {
        $process = [System.Diagnostics.Process]::Start($info)
    } catch {
        Exit-Build ('cannot run podman.exe: ' + $_.Exception.Message)
    }
    try {
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        return [pscustomobject]@{
            Code = $process.ExitCode
            Stdout = ($stdout.Result -replace "`0", '').Replace("`r`n", "`n").Trim()
            Stderr = ($stderr.Result -replace "`0", '').Replace("`r`n", "`n").Trim()
        }
    } finally {
        $process.Dispose()
    }
}

function Get-ProbeDetail($Result) {
    if ($Result.Stderr) { return $Result.Stderr }
    return $Result.Stdout
}

function Test-LeaseReparsePoint([string]$Path) {
    try {
        $attributes = [IO.File]::GetAttributes($Path)
    } catch {
        return $false
    }
    return (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Assert-LeasePath([string]$Path) {
    # The machine lease of the hull wrappers uses no links, and its folders belong to
    # the operator or to Administrators.
    $current = [IO.Path]::GetFullPath($Path)
    while (-not [string]::IsNullOrEmpty($current)) {
        if (([IO.Directory]::Exists($current) -or [IO.File]::Exists($current)) -and (Test-LeaseReparsePoint $current)) {
            Exit-Build ($current + ' is a link (reparse point); the machine lease does not use links')
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ([string]::IsNullOrEmpty($parent) -or $parent -ceq $current) { break }
        $current = $parent
    }
    if ($onWindows -and [IO.Directory]::Exists($Path)) {
        $owner = (Get-Acl -LiteralPath $Path).GetOwner([Security.Principal.SecurityIdentifier])
        $administrators = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
        if ($owner -ne [Security.Principal.WindowsIdentity]::GetCurrent().User -and $owner -ne $administrators) {
            Exit-Build ($Path + ' belongs to another account (' + $owner + '); remove it or ask its owner')
        }
    }
}

function Get-LeaseFolder([string]$MachineName) {
    # The machine lease of the hull wrappers (hull docs/templates/windows.md.tmpl,
    # "Machine lease for host tools"): %LOCALAPPDATA%\hull\machines\<machine>\
    # with sessions\.
    if ([string]::IsNullOrEmpty($env:LOCALAPPDATA)) {
        Exit-Build 'LOCALAPPDATA is not set, so the machine lease cannot be created'
    }
    $machineDir = [IO.Path]::Combine([IO.Path]::GetFullPath($env:LOCALAPPDATA), 'hull', 'machines', $MachineName)
    $sessionsDir = [IO.Path]::Combine($machineDir, 'sessions')
    Assert-LeasePath $sessionsDir
    [void][IO.Directory]::CreateDirectory($sessionsDir)
    Assert-LeasePath $machineDir
    Assert-LeasePath $sessionsDir
    return [pscustomobject]@{ Base = $machineDir; Sessions = $sessionsDir }
}

function Test-InnerIOException($ErrorRecord) {
    # PowerShell wraps constructor failures in MethodInvocationException.
    $exception = $ErrorRecord.Exception
    while ($null -ne $exception) {
        if ($exception -is [IO.FileNotFoundException]) { return 'missing' }
        if ($exception -is [IO.IOException]) { return 'busy' }
        $exception = $exception.InnerException
    }
    return ''
}

function Open-LeaseLifecycle($Folders) {
    $lockPath = [IO.Path]::Combine($Folders.Base, 'lifecycle.lock')
    if ([IO.Directory]::Exists($lockPath) -or (Test-LeaseReparsePoint $lockPath)) {
        Exit-Build ('unsafe lifecycle lock path: ' + $lockPath)
    }
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        try {
            return (New-Object IO.FileStream($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite,
                [IO.FileShare]::None))
        } catch {
            if ((Test-InnerIOException $_) -ne 'busy') { throw }
            Start-Sleep -Milliseconds 100
        }
    }
    Exit-Build ('timed out waiting for the Podman machine lifecycle lock (' + $lockPath + ')')
}

function Test-OtherLeaseHeld([string]$SessionsDir) {
    # A session file that opens without sharing is stale and is deleted on close.
    $live = $false
    foreach ($candidate in @([IO.Directory]::GetFiles($SessionsDir, '*.lock'))) {
        if (Test-LeaseReparsePoint $candidate) { continue }
        try {
            $probe = New-Object IO.FileStream($candidate, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite,
                [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
            $probe.Dispose()
            if ([IO.File]::Exists($candidate)) {
                try { [IO.File]::Delete($candidate) } catch { $null = $_ }
            }
        } catch {
            if ((Test-InnerIOException $_) -ne 'missing') { $live = $true }
        }
    }
    return $live
}

function Get-MachineList {
    $result = Invoke-PodmanProbe @('machine', 'list', '--format', 'json')
    if ($result.Code -ne 0) {
        Exit-Build ('cannot list Podman machines: ' + (Get-ProbeDetail $result))
    }
    if ([string]::IsNullOrEmpty($result.Stdout) -or $result.Stdout -ceq 'null') { return , @() }
    try {
        $parsed = $result.Stdout | ConvertFrom-Json
    } catch {
        Exit-Build ('podman machine list returned invalid JSON: ' + $_.Exception.Message)
    }
    $items = New-Object 'System.Collections.Generic.List[object]'
    foreach ($entry in @($parsed)) {
        if ($null -eq $entry) { continue }
        $nameProp = $entry.PSObject.Properties['Name']
        if ($null -eq $nameProp -or -not ($nameProp.Value -is [string])) { continue }
        $runningProp = $entry.PSObject.Properties['Running']
        $startingProp = $entry.PSObject.Properties['Starting']
        $items.Add([pscustomobject]@{
            Name = $nameProp.Value.TrimEnd('*')
            Running = ($null -ne $runningProp -and [bool]$runningProp.Value)
            Starting = ($null -ne $startingProp -and [bool]$startingProp.Value)
        })
    }
    return , $items.ToArray()
}

function Enter-HullMachineLease([string]$MachineName) {
    # Joins the machine lease: refuses another running machine and a missing or rootful
    # one, holds a session file, and starts the machine when it is stopped.
    $folders = Get-LeaseFolder $MachineName
    $lifecycle = Open-LeaseLifecycle $folders
    try {
        $target = $null
        foreach ($item in (Get-MachineList)) {
            if ($item.Name -ceq $MachineName) {
                $target = $item
            } elseif ($item.Running -or $item.Starting) {
                Exit-Build ('another Podman machine (' + $item.Name + ') is running; stop it with podman machine stop ' +
                    $item.Name + ' and retry')
            }
        }
        if ($null -eq $target) {
            Exit-Build ('the Podman machine ' + $MachineName + ' does not exist; run --hull-install or --hull-setup ' +
                'with a hull wrapper to create it, or pass -Machine')
        }
        $inspected = Invoke-PodmanProbe @('machine', 'inspect', $MachineName)
        $rootful = $null
        if ($inspected.Code -eq 0) {
            try {
                # Windows PowerShell 5.1 returns a JSON array as one object: unroll it from a variable.
                $parsed = $inspected.Stdout | ConvertFrom-Json
                $rootfulProp = @($parsed)[0].PSObject.Properties['Rootful']
                if ($null -ne $rootfulProp) { $rootful = $rootfulProp.Value }
            } catch {
                $rootful = $null
            }
        }
        if ($inspected.Code -ne 0) {
            Exit-Build ('cannot inspect the Podman machine ' + $MachineName + ': ' + (Get-ProbeDetail $inspected))
        }
        if ($rootful -isnot [bool] -or $rootful) {
            Exit-Build ('the Podman machine ' + $MachineName + ' must use rootless Podman')
        }
        $sessionPath = [IO.Path]::Combine($folders.Sessions,
            ([string]$PID + '-' + [guid]::NewGuid().ToString('N') + '.lock'))
        $stream = New-Object IO.FileStream($sessionPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
        $script:Lease = [pscustomobject]@{ Machine = $MachineName; Folders = $folders; Path = $sessionPath; Stream = $stream }
        if (-not $target.Running) {
            [Console]::Out.WriteLine('Starting the Podman machine ' + $MachineName + '...')
            $started = Invoke-PodmanProbe @('machine', 'start', $MachineName)
            if ($started.Code -ne 0 -and -not $started.Stderr.ToLowerInvariant().Contains('already running')) {
                Exit-Build ('cannot start the Podman machine ' + $MachineName + ': ' + (Get-ProbeDetail $started))
            }
        }
    } finally {
        $lifecycle.Dispose()
    }
}

function Exit-HullMachineLease {
    # Leaves the machine lease and stops the machine when no other session file is held.
    if ($null -eq $script:Lease) { return }
    $lease = $script:Lease
    $script:Lease = $null
    $lifecycle = Open-LeaseLifecycle $lease.Folders
    try {
        try { $lease.Stream.Dispose() } catch { $null = $_ }
        if ([IO.File]::Exists($lease.Path)) {
            try { [IO.File]::Delete($lease.Path) } catch { $null = $_ }
        }
        if (-not (Test-OtherLeaseHeld $lease.Folders.Sessions)) {
            [Console]::Out.WriteLine('Stopping the Podman machine ' + $lease.Machine + '...')
            $stopped = Invoke-PodmanProbe @('machine', 'stop', $lease.Machine)
            if ($stopped.Code -ne 0) {
                $lower = $stopped.Stderr.ToLowerInvariant()
                if (-not ($lower.Contains('already stopped') -or $lower.Contains('not running'))) {
                    [Console]::Error.WriteLine('build.ps1: warning: cannot stop the Podman machine ' + $lease.Machine +
                        ': ' + (Get-ProbeDetail $stopped))
                }
            }
        }
    } finally {
        $lifecycle.Dispose()
    }
}

function Get-FullPath([string]$Path) {
    return [IO.Path]::GetFullPath($Path).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
}

function Test-Inside([string]$Path, [string]$Directory) {
    $comparison = [StringComparison]::OrdinalIgnoreCase
    if ([IO.Path]::DirectorySeparatorChar -eq '/') { $comparison = [StringComparison]::Ordinal }
    if ([string]::Equals($Path, $Directory, $comparison)) { return $true }
    foreach ($separator in @([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)) {
        if ($Path.StartsWith($Directory + $separator, $comparison)) { return $true }
    }
    return $false
}

function ConvertTo-MachinePath([string]$Path) {
    # Returns the path under which the Podman machine (WSL provider) sees a full
    # Windows path: C:\Kits\al2023 is /mnt/c/Kits/al2023. A path that is already
    # absolute POSIX, as PowerShell 7 gives on Linux, is kept. Returns '' for
    # any other path, such as \\server\share or \\?\C:\: the machine mounts drive
    # letters only.
    if ($Path -match '^([A-Za-z]):(?:[\\/](.*))?$') {
        $result = '/mnt/' + $Matches[1].ToLowerInvariant()
        if ($Matches[2]) { $result += '/' + ($Matches[2] -replace '\\', '/') }
        return $result
    }
    if ($Path -match '^/(?!/)') { return $Path }
    return ''
}

function ConvertTo-ShellWord([string]$Text) {
    # Quotes text as one word for the POSIX shell of the machine's user.
    return "'" + $Text.Replace("'", "'\''") + "'"
}

function Get-WriteTime([string]$Path) {
    # The file's last write time, or $null when it does not exist.
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return (Get-Item -LiteralPath $Path).LastWriteTimeUtc }
    return $null
}

function Get-RecipeField($Recipe, [string]$Field) {
    if ($Recipe -isnot [Management.Automation.PSCustomObject]) { return $null }
    $property = $Recipe.PSObject.Properties[$Field]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Resolve-Architecture([string]$Requested) {
    $raw = $Requested
    if (-not $raw) {
        try {
            $raw = [string][Runtime.InteropServices.RuntimeInformation]::OSArchitecture
        } catch {
            $raw = ''
        }
        if (-not $raw) {
            if ($env:PROCESSOR_ARCHITEW6432) {
                $raw = $env:PROCESSOR_ARCHITEW6432
            } elseif ($env:PROCESSOR_ARCHITECTURE) {
                $raw = $env:PROCESSOR_ARCHITECTURE
            }
        }
    }
    switch ($raw.ToLowerInvariant()) {
        'x86_64' { return 'x86_64' }
        'amd64' { return 'x86_64' }
        'x64' { return 'x86_64' }
        'aarch64' { return 'aarch64' }
        'arm64' { return 'aarch64' }
        default { return '' }
    }
}

function ConvertTo-JsonString([string]$Value) {
    return '"' + $Value.Replace('\', '\\').Replace('"', '\"') + '"'
}

function Format-MirrorProfileJson(
    [string]$ProfileName,
    [string]$Revision,
    [bool]$IsDefault,
    [object[]]$UpstreamList
) {
    $items = @($UpstreamList)
    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add('{')
    [void]$lines.Add('  "schema": 1,')
    [void]$lines.Add('  "name": ' + (ConvertTo-JsonString $ProfileName) + ',')
    [void]$lines.Add('  "revision": ' + (ConvertTo-JsonString $Revision) + ',')
    [void]$lines.Add('  "default": ' + $(if ($IsDefault) { 'true' } else { 'false' }) + ',')
    [void]$lines.Add('  "upstreams": [')
    for ($u = 0; $u -lt $items.Count; $u++) {
        $item = $items[$u]
        $artifacts = @()
        if ($null -ne $item.ArtifactBaseUrls) {
            $artifacts = @($item.ArtifactBaseUrls)
        }
        $fields = New-Object System.Collections.Generic.List[string]
        [void]$fields.Add('      "id": ' + (ConvertTo-JsonString $item.Id))
        [void]$fields.Add('      "ecosystem": ' + (ConvertTo-JsonString $item.Ecosystem))
        [void]$fields.Add('      "base_url": ' + (ConvertTo-JsonString $item.BaseUrl))
        if ($item.Layout) {
            [void]$fields.Add('      "layout": ' + (ConvertTo-JsonString $item.Layout))
        }
        if ($artifacts.Count -gt 0) {
            $artLines = New-Object System.Collections.Generic.List[string]
            [void]$artLines.Add('      "artifact_bases": [')
            for ($i = 0; $i -lt $artifacts.Count; $i++) {
                $artComma = if ($i -lt ($artifacts.Count - 1)) { ',' } else { '' }
                [void]$artLines.Add('        {"base_url": ' + (ConvertTo-JsonString $artifacts[$i]) + '}' + $artComma)
            }
            [void]$artLines.Add('      ]')
            [void]$fields.Add(($artLines -join "`n"))
        }
        [void]$lines.Add('    {')
        for ($f = 0; $f -lt $fields.Count; $f++) {
            $fieldComma = if ($f -lt ($fields.Count - 1)) { ',' } else { '' }
            [void]$lines.Add($fields[$f] + $fieldComma)
        }
        $uComma = if ($u -lt ($items.Count - 1)) { ',' } else { '' }
        [void]$lines.Add('    }' + $uComma)
    }
    [void]$lines.Add('  ]')
    [void]$lines.Add('}')
    return ($lines -join "`n") + "`n"
}

function Write-AtomicFile([string]$Directory, [string]$FileName, [byte[]]$Bytes) {
    $target = Join-Path $Directory $FileName
    $staged = Join-Path $Directory ('.' + $FileName + '.' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [void][IO.Directory]::CreateDirectory($Directory)
        [IO.File]::WriteAllBytes($staged, $Bytes)
        if ([IO.File]::Exists($target)) {
            # [NullString]::Value: a plain $null would reach .NET as an empty backup path.
            [IO.File]::Replace($staged, $target, [NullString]::Value)
        } else {
            [IO.File]::Move($staged, $target)
        }
    } catch {
        $reason = $_.Exception.Message
        Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
        Exit-Build ('cannot write ' + $target + ': ' + $reason)
    }
    return $target
}


function Write-RecipeReadOnly([string]$Path, [bool]$Enabled) {
    # On Windows the recipe is published with the read-only attribute: the sandbox
    # sees DrvFS files without it as group- and world-writable and refuses them.
    $attributes = [IO.File]::GetAttributes($Path)
    if ($Enabled) {
        $attributes = $attributes -bor [IO.FileAttributes]::ReadOnly
    } else {
        $attributes = $attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
    }
    [IO.File]::SetAttributes($Path, [IO.FileAttributes]$attributes)
}

function Restore-RecipeReadOnly([string]$Path, [bool]$WasReadOnly) {
    # After a failed build, give a recipe left by an earlier build its attribute back.
    if ($WasReadOnly -and [IO.File]::Exists($Path)) {
        try { Write-RecipeReadOnly $Path $true } catch {
            [Console]::Error.WriteLine('build.ps1: could not restore the read-only attribute on ' + $Path + ': ' +
                $_.Exception.Message)
        }
    }
}

$kit = Get-FullPath $PSScriptRoot
$machineKit = ConvertTo-MachinePath $kit
if (-not $machineKit) {
    Exit-Build ('the kit ' + $kit + ' is not on a drive letter; the Podman machine reaches Windows files only ' +
        'through drive letters, so copy the kit to a local drive')
}

# The output files must stay outside the kit: the sandbox refuses files inside a
# session's writable mounts, and the kit must not become a workspace.
if (-not $RecipeDir) {
    if (-not $env:LOCALAPPDATA) { Exit-Build 'LOCALAPPDATA is not set; pass -RecipeDir' }
    $RecipeDir = Join-Path $env:LOCALAPPDATA 'al2023-systemd-toolchain'
}
# A relative -RecipeDir is relative to the PowerShell location, not to the process's directory.
try {
    $RecipeDir = Get-FullPath ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RecipeDir))
} catch {
    Exit-Build ('cannot use the recipe directory ' + $RecipeDir + ': ' + $_.Exception.Message +
        '; choose a directory on a local drive (-RecipeDir)')
}
if (Test-Inside $RecipeDir $kit) {
    Exit-Build ('the recipe directory ' + $RecipeDir + ' is inside the kit; the sandbox refuses recipes inside a ' +
        "session's writable mounts, so choose a directory outside it (-RecipeDir)")
}
$machineRecipeDir = ConvertTo-MachinePath $RecipeDir
if (-not $machineRecipeDir) {
    Exit-Build ('the recipe directory ' + $RecipeDir + ' is not on a drive letter; the Podman machine reaches ' +
        'Windows files only through drive letters, so choose a directory on a local drive (-RecipeDir)')
}

# Discover available architectures from mirrors\al2023.<arch>.json before invoking Podman.
$mirrorsDir = Join-Path $kit 'mirrors'
if (-not (Test-Path -LiteralPath $mirrorsDir -PathType Container)) {
    Exit-Build ('no reviewed mirrors directory found under ' + $mirrorsDir)
}
$availableArches = @(
    Get-ChildItem -LiteralPath $mirrorsDir -Filter ($DefaultMirrorName + '.*.json') -File |
    ForEach-Object { $_.Name.Substring($DefaultMirrorName.Length + 1, $_.Name.Length - $DefaultMirrorName.Length - 6) } |
    Sort-Object -Unique
)
if ($availableArches.Count -eq 0) {
    Exit-Build ('no reviewed ' + $DefaultMirrorName + ' mirror profile found under ' + $mirrorsDir)
}

$selectedArch = Resolve-Architecture $Arch
if (-not $selectedArch) {
    Exit-Build ("unsupported architecture '" + $Arch + "'; use one of: " + ($availableArches -join ', '))
}
if ($availableArches -notcontains $selectedArch) {
    Exit-Build ('no reviewed Amazon Linux 2023 mirror profile for architecture ' + $selectedArch +
        '; available: ' + ($availableArches -join ', ') + ' (see README.md)')
}

# Validate mirror name and load AL2023 split-CDN mirror profile before invoking Podman.
if (-not $MirrorName -or ($MirrorName -cnotmatch '^[a-z0-9][a-z0-9._-]{0,63}\z')) {
    Exit-Build ("invalid -MirrorName '" + $MirrorName + "': must match [a-z0-9][a-z0-9._-]{0,63}")
}
$sourceMirror = Join-Path $mirrorsDir ($DefaultMirrorName + '.' + $selectedArch + '.json')
if (-not (Test-Path -LiteralPath $sourceMirror -PathType Leaf)) {
    Exit-Build ('cannot read the kit''s mirror profile ' + $sourceMirror)
}
try {
    $mirrorRawBytes = [IO.File]::ReadAllBytes($sourceMirror)
    $parsedMirror = $Utf8NoBom.GetString($mirrorRawBytes) | ConvertFrom-Json
} catch {
    Exit-Build ('cannot read ' + $sourceMirror + ': ' + $_.Exception.Message)
}
$sourceMirrorName = Get-RecipeField $parsedMirror 'name'
if (-not (($sourceMirrorName -is [string]) -and ($sourceMirrorName -ceq $DefaultMirrorName))) {
    Exit-Build ($sourceMirror + ' does not name the mirror profile ' + $DefaultMirrorName)
}
$mirrorRevision = Get-RecipeField $parsedMirror 'revision'
if (-not (($mirrorRevision -is [string]) -and ($mirrorRevision -cmatch '^[0-9A-Za-z][0-9A-Za-z._+-]{0,63}\z'))) {
    Exit-Build ($sourceMirror + ' has no usable revision: ' + [string]$mirrorRevision)
}
$rawUpstreams = @(Get-RecipeField $parsedMirror 'upstreams')
if ($rawUpstreams.Count -lt 1 -or $null -eq $rawUpstreams[0]) {
    Exit-Build ($sourceMirror + ' defines no upstream')
}

$upstreamList = New-Object System.Collections.Generic.List[object]
foreach ($rawUpstream in $rawUpstreams) {
    $uId = Get-RecipeField $rawUpstream 'id'
    $uEco = Get-RecipeField $rawUpstream 'ecosystem'
    $uBaseUrl = Get-RecipeField $rawUpstream 'base_url'
    $uLayout = Get-RecipeField $rawUpstream 'layout'
    if (-not (($uId -is [string]) -and $uId) -or
        -not (($uEco -is [string]) -and $uEco) -or
        -not (($uBaseUrl -is [string]) -and $uBaseUrl)) {
        Exit-Build ($sourceMirror + ' has an invalid upstream definition')
    }
    if ($null -ne $uLayout -and -not ($uLayout -is [string])) {
        Exit-Build ($sourceMirror + ' has an invalid layout value')
    }
    $artifactBaseList = New-Object System.Collections.Generic.List[string]
    $rawArtifacts = Get-RecipeField $rawUpstream 'artifact_bases'
    if ($null -ne $rawArtifacts) {
        foreach ($entry in @($rawArtifacts)) {
            $entryUrl = Get-RecipeField $entry 'base_url'
            if (-not (($entryUrl -is [string]) -and $entryUrl)) {
                Exit-Build ($sourceMirror + ' has an invalid artifact_bases entry')
            }
            [void]$artifactBaseList.Add($entryUrl)
        }
    }
    $layoutValue = ''
    if ($null -ne $uLayout) { $layoutValue = [string]$uLayout }
    [void]$upstreamList.Add([pscustomobject]@{
        Id = $uId
        Ecosystem = $uEco
        BaseUrl = $uBaseUrl
        Layout = $layoutValue
        ArtifactBaseUrls = $artifactBaseList.ToArray()
    })
}
[object[]]$validatedUpstreams = $upstreamList.ToArray()

if (($MirrorName -ceq $DefaultMirrorName) -and (-not $MirrorDefault.IsPresent)) {
    $mirrorBytes = $mirrorRawBytes
} else {
    $mirrorJson = Format-MirrorProfileJson $MirrorName $mirrorRevision $MirrorDefault.IsPresent $validatedUpstreams
    $mirrorBytes = $Utf8NoBom.GetBytes($mirrorJson)
}
if ($mirrorBytes.Length -gt $MaxProfileBytes) {
    Exit-Build 'mirror profile exceeds the 64 KiB sandbox limit'
}
$mirrorFileName = $MirrorName + '-mirror-' + $mirrorRevision + '.json'
$recipe = Join-Path $RecipeDir ($Tool + '-' + $Version + '.json')

# The wrappers' --hull-toolchain add and --hull-mirror add refuse
# files inside the directory they run from, or inside that directory's parent
# when setup saved the worktree scope. The output directory is never inside the
# kit, so the kit is accepted unless its parent contains it, as with a kit
# cloned directly in the home directory; the kit's tests directory, whose parent
# is the kit, is accepted in every case.
$registerDir = $kit
$kitParent = [IO.Path]::GetDirectoryName($kit)
if ($kitParent) { $kitParent = Get-FullPath $kitParent }
if (-not $kitParent -or (Test-Inside $recipe $kitParent)) {
    $registerDir = Join-Path $kit 'tests'
    if (-not (Test-Path -LiteralPath $registerDir -PathType Container)) {
        Exit-Build ('the kit has no tests directory (' + $registerDir + '); move the kit into a subdirectory such as C:\Kits\ and run the build again')
    }
}

if (-not $MirrorOnly.IsPresent) {
    # The image must land in the machine's rootless storage, where the sandbox runs.
    $podmanCommand = Get-Command -Name 'podman.exe' -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $podmanCommand) {
        Exit-Build 'podman.exe was not found; install Podman Desktop and run --hull-install with a hull wrapper (README.md)'
    }
    $script:PodmanExe = $podmanCommand.Path
    if ([string]::IsNullOrEmpty($Machine)) { $Machine = $env:HULL_CORE_WINDOWS_MACHINE }
    if ([string]::IsNullOrEmpty($Machine)) { $Machine = 'hull' }
    if ($Machine -cnotmatch '^[A-Za-z0-9][A-Za-z0-9_.-]{0,62}$') {
        Exit-Build ("invalid -Machine name '" + $Machine + "': use letters, digits, '.', '_' and '-'")
    }
    # build.sh checks the engine (rootless, not root), trusts the machine's CA
    # bundle, builds, and writes al2023-systemd-1.1.0.json; this script then
    # writes the mirror profile natively on Windows and prints Windows paths.
    # build.sh replaces the recipe from the machine, which a read-only Windows file
    # would refuse: clear the attribute for the build and set it again afterwards.
    $recipeWasReadOnly = $false
    if ($onWindows -and [IO.File]::Exists($recipe)) {
        $recipeWasReadOnly = (([IO.File]::GetAttributes($recipe) -band [IO.FileAttributes]::ReadOnly) -ne 0)
        if ($recipeWasReadOnly) {
            try { Write-RecipeReadOnly $recipe $false } catch {
                Exit-Build ('cannot clear the read-only attribute on ' + $recipe + ': ' + $_.Exception.Message)
            }
        }
    }
    $before = Get-WriteTime $recipe
    $command = 'bash ' + (ConvertTo-ShellWord ($machineKit + '/build.sh')) + ' --arch ' +
        (ConvertTo-ShellWord $selectedArch) + ' --recipe-dir ' +
        (ConvertTo-ShellWord $machineRecipeDir) + ' --no-mirror --no-register-hint'
    # Join the hull wrappers' machine lease for the build, and leave it on every exit.
    $recipeBuilt = $false
    $script:Lease = $null
    try {
        Enter-HullMachineLease $Machine
        # Like the probes, the build ignores the operator's Podman connection settings.
        foreach ($name in @('CONTAINER_HOST', 'CONTAINER_CONNECTION', 'DOCKER_HOST')) {
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        Write-Output ('Running build.sh in the Podman machine ' + $Machine)
        & podman.exe machine ssh $Machine $command
        $code = $LASTEXITCODE
        $after = Get-WriteTime $recipe
        if ($code -ne 0 -or $null -eq $after -or $after -eq $before) {
            $reason = 'exit code ' + $code
            if ($code -eq 0) { $reason += ', but ' + $recipe + ' was not written' }
            Exit-Build ('the build in the Podman machine failed (' + $reason + '); the machine saw the kit as ' +
                $machineKit + ' and the recipe directory as ' + $machineRecipeDir)
        }
        $recipeBuilt = $true
    } finally {
        Exit-HullMachineLease
        if (-not $recipeBuilt) { Restore-RecipeReadOnly $recipe $recipeWasReadOnly }
    }
    if ($onWindows) {
        try { Write-RecipeReadOnly $recipe $true } catch {
            Exit-Build ('cannot set the read-only attribute on ' + $recipe + ': ' + $_.Exception.Message)
        }
    }
}

$mirrorProfile = Write-AtomicFile $RecipeDir $mirrorFileName $mirrorBytes

Write-Output ''
if ($MirrorOnly.IsPresent) {
    Write-Output ('Installed the ' + $MirrorName + ' Amazon Linux 2023 RPM mirror profile (' + $selectedArch + '; skipped image build: -MirrorOnly).')
} else {
    Write-Output ('Built localhost/' + $Tool + ':' + $Version + ' (' + $selectedArch + ') and installed the ' + $MirrorName + ' Amazon Linux 2023 RPM mirror profile.')
}

if (-not $NoRegisterHint.IsPresent) {
    $quotedDir = $registerDir.Replace("'", "''")
    if (-not $MirrorOnly.IsPresent) {
        Write-Output ('Recipe (' + $Tool + '): ' + $recipe)
    }
    Write-Output ('Mirror profile: ' + $mirrorProfile)
    if (-not $MirrorOnly.IsPresent) {
        Write-Output ''
        Write-Output ('Register the toolchain from PowerShell with any sandbox wrapper (' + $Wrappers + '), for example:')
        Write-Output ''
        Write-Output ("  Set-Location -LiteralPath '" + $quotedDir + "'")
        Write-Output ("  hull-core --hull-toolchain add '" + $recipe.Replace("'", "''") + "'")
        Write-Output ''
        Write-Output 'Optionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):'
    } else {
        Write-Output ''
        Write-Output ('Register and verify the Amazon Linux 2023 RPM mirror profile from PowerShell with any sandbox wrapper (' + $Wrappers + '), for example:')
    }
    Write-Output ''
    Write-Output ("  Set-Location -LiteralPath '" + $quotedDir + "'")
    Write-Output ("  hull-core --hull-mirror add '" + $mirrorProfile.Replace("'", "''") + "'")
    Write-Output ("  hull-core --hull-mirror verify '" + $MirrorName.Replace("'", "''") + "'")
    if (-not $MirrorDefault.IsPresent) {
        Write-Output ''
        Write-Output ('Note: ' + $Tool + ' is image-only (default: false), so activate ' + $MirrorName +
            ' with -MirrorDefault or workspace .hull-mirrors.json ({"profiles": ["' + $MirrorName + '"]}).')
    }
    Write-Output ''
    Write-Output 'Run registration commands as printed, not from your home directory: the wrappers refuse files inside the directory they run from.'
    if (-not $MirrorOnly.IsPresent) {
        Write-Output 'Close running sessions that have a container engine before replacing an installed image toolchain.'
    }
}
