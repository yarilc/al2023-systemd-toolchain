<#
.SYNOPSIS
Builds localhost/al2023-systemd:1.0.0 in the Podman machine's rootless engine
and installs its sandbox toolchain recipe and companion Amazon Linux 2023
split-CDN RPM mirror profile outside the kit (README.md, Operators: Windows
(Podman Machine)).

.DESCRIPTION
Runs the kit's build.sh inside the Podman machine through podman machine ssh,
as the machine's user, passing --no-mirror --no-register-hint so the image
lands in the machine's rootless storage and al2023-systemd-1.0.0.json is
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
The Podman machine where the sandbox runs (default: podman-machine-default).

.PARAMETER RecipeDir
Where to write al2023-systemd-1.0.0.json and the mirror profile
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
    [string]$Machine = 'podman-machine-default',
    [string]$RecipeDir = '',
    [AllowEmptyString()][string]$MirrorName = 'al2023',
    [switch]$MirrorDefault,
    [switch]$MirrorOnly,
    [switch]$NoRegisterHint
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

$Tool = 'al2023-systemd'
$Version = '1.0.0'
$DefaultMirrorName = 'al2023'
$MaxProfileBytes = 65536
$Wrappers = 'sandbox-container, claude-container, codex-container, opencode-container, pi-container or antigravity-container'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Exit-Build([string]$Message) {
    [Console]::Error.WriteLine('build.ps1: ' + $Message)
    exit 1
}

function Invoke-Podman {
    # Runs podman.exe with the arguments; returns its standard output lines and sets $LASTEXITCODE.
    param([string[]]$Arguments)
    $output = @(& podman.exe @Arguments)
    return , $output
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

# The wrappers' --container-toolchain add and --container-mirror add refuse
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
        Exit-Build ('the kit has no tests directory (' + $registerDir + '); clone the kit again')
    }
}

if (-not $MirrorOnly.IsPresent) {
    # The image must land in the machine's rootless storage, where the sandbox runs.
    if (-not (Get-Command -Name 'podman.exe' -CommandType Application -ErrorAction SilentlyContinue)) {
        Exit-Build 'podman.exe was not found; install Podman Desktop and create a rootless machine (README.md)'
    }
    $state = ''
    $inspected = Invoke-Podman @('machine', 'inspect', $Machine)
    if ($LASTEXITCODE -eq 0) {
        try {
            # Windows PowerShell 5.1 returns a JSON array as one object: unroll it from a variable.
            $parsed = ($inspected -join "`n") | ConvertFrom-Json
            $state = [string](@($parsed)[0].State)
        } catch {
            $state = ''
        }
    }
    if ($state -ne 'running') {
        if (-not $state) { $state = 'missing' }
        Exit-Build ('the Podman machine ' + $Machine + ' is ' + $state + '; start it with Podman Desktop or ' +
            'podman machine start, then run build.ps1 again')
    }

    # build.sh checks the engine (rootless, not root), trusts the machine's CA
    # bundle, builds, and writes al2023-systemd-1.0.0.json; this script then
    # writes the mirror profile natively on Windows and prints Windows paths.
    $before = Get-WriteTime $recipe
    $command = 'bash ' + (ConvertTo-ShellWord ($machineKit + '/build.sh')) + ' --arch ' +
        (ConvertTo-ShellWord $selectedArch) + ' --recipe-dir ' +
        (ConvertTo-ShellWord $machineRecipeDir) + ' --no-mirror --no-register-hint'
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
        Write-Output ("  sandbox-container --container-toolchain add '" + $recipe.Replace("'", "''") + "'")
        Write-Output ''
        Write-Output 'Optionally register and verify the Amazon Linux 2023 RPM mirror profile (for mirror or provider mode):'
    } else {
        Write-Output ''
        Write-Output ('Register and verify the Amazon Linux 2023 RPM mirror profile from PowerShell with any sandbox wrapper (' + $Wrappers + '), for example:')
    }
    Write-Output ''
    Write-Output ("  Set-Location -LiteralPath '" + $quotedDir + "'")
    Write-Output ("  sandbox-container --container-mirror add '" + $mirrorProfile.Replace("'", "''") + "'")
    Write-Output ("  sandbox-container --container-mirror verify '" + $MirrorName.Replace("'", "''") + "'")
    if (-not $MirrorDefault.IsPresent) {
        Write-Output ''
        Write-Output ('Note: ' + $Tool + ' is image-only (default: false), so activate ' + $MirrorName +
            ' with -MirrorDefault or workspace .sandbox-mirrors.json ({"profiles": ["' + $MirrorName + '"]}).')
    }
    Write-Output ''
    Write-Output 'Run registration commands as printed, not from your home directory: the wrappers refuse files inside the directory they run from.'
    if (-not $MirrorOnly.IsPresent) {
        Write-Output 'Close running sessions that have a container engine before replacing an installed image toolchain.'
    }
}
