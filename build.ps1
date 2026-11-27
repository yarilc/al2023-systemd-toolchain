<#
.SYNOPSIS
Builds localhost/al2023-systemd:1.0.0 in the Podman machine's rootless engine
and writes its sandbox toolchain recipe outside the kit
(README.md, Operators: Windows (Podman Machine)).

.DESCRIPTION
Runs the kit's build.sh inside the Podman machine through podman machine ssh,
as the machine's user. The build is the Linux one: the image lands in the
rootless storage where the sandbox's toolchain command looks for local images,
and the build's downloads trust the machine's CA bundle (on a network that
re-signs TLS, import the Windows certificates once with
podman machine set --import-native-ca). The machine reaches Windows files
through its drive mounts (C:\ is /mnt/c), so the kit and the recipe directory
must be on a drive letter. The script never changes the sandbox toolchain
library: it prints the command that registers the recipe.

.PARAMETER Machine
The Podman machine where the sandbox runs (default: podman-machine-default).

.PARAMETER RecipeDir
Where to write al2023-systemd-1.0.0.json
(default: %LOCALAPPDATA%\al2023-systemd-toolchain).
#>
[CmdletBinding()]
param(
    [string]$Machine = 'podman-machine-default',
    [string]$RecipeDir = ''
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

$Version = '1.0.0'
$Wrappers = 'sandbox-container, claude-container, codex-container, opencode-container, pi-container or antigravity-container'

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

$kit = Get-FullPath $PSScriptRoot

# The recipe must stay outside the kit: the sandbox refuses a recipe inside a
# session's writable mounts, and the kit must not become a workspace.
if (-not $RecipeDir) {
    if (-not $env:LOCALAPPDATA) { Exit-Build 'LOCALAPPDATA is not set; pass -RecipeDir' }
    $RecipeDir = Join-Path $env:LOCALAPPDATA 'al2023-systemd-toolchain'
}
$RecipeDir = Get-FullPath $RecipeDir
if (Test-Inside $RecipeDir $kit) {
    Exit-Build ('the recipe directory ' + $RecipeDir + ' is inside the kit; the sandbox refuses recipes inside a ' +
        "session's writable mounts, so choose a directory outside it (-RecipeDir)")
}

# build.sh runs in the machine, which reaches Windows files through drive letters only.
$machineKit = ConvertTo-MachinePath $kit
if (-not $machineKit) {
    Exit-Build ('the kit ' + $kit + ' is not on a drive letter; the Podman machine reaches Windows files only ' +
        'through drive letters, so copy the kit to a local drive')
}
$machineRecipeDir = ConvertTo-MachinePath $RecipeDir
if (-not $machineRecipeDir) {
    Exit-Build ('the recipe directory ' + $RecipeDir + ' is not on a drive letter; the Podman machine reaches ' +
        'Windows files only through drive letters, so choose a directory on a local drive (-RecipeDir)')
}
$recipe = Join-Path $RecipeDir ('al2023-systemd-' + $Version + '.json')

# The wrappers' --container-toolchain add refuses a recipe inside the directory
# it runs from, or inside that directory's parent when setup saved the worktree
# scope. The recipe is never inside the kit, so the kit is accepted unless its
# parent contains the recipe, as with a kit cloned directly in the home
# directory; the kit's tests directory, whose parent is the kit, is accepted
# in every case.
$registerDir = $kit
$kitParent = [IO.Path]::GetDirectoryName($kit)
if ($kitParent) { $kitParent = Get-FullPath $kitParent }
if (-not $kitParent -or (Test-Inside $recipe $kitParent)) {
    $registerDir = Join-Path $kit 'tests'
    if (-not (Test-Path -LiteralPath $registerDir -PathType Container)) {
        Exit-Build ('the kit has no tests directory (' + $registerDir + '); clone the kit again')
    }
}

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
# bundle, builds, and writes the recipe; this script prints the Windows path.
$before = Get-WriteTime $recipe
$command = 'bash ' + (ConvertTo-ShellWord ($machineKit + '/build.sh')) + ' --recipe-dir ' +
    (ConvertTo-ShellWord $machineRecipeDir) + ' --no-register-hint'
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

Write-Output ''
Write-Output ('Recipe: ' + $recipe)
Write-Output ''
Write-Output ('Register the toolchain from PowerShell with any sandbox wrapper (' + $Wrappers + '), for example:')
Write-Output ''
Write-Output ('  Set-Location -LiteralPath ''' + $registerDir.Replace("'", "''") + '''')
Write-Output ('  sandbox-container --container-toolchain add ''' + $recipe.Replace("'", "''") + '''')
Write-Output ''
Write-Output 'Run them as printed, not from your home directory: the wrappers refuse a recipe inside the directory they run from.'
Write-Output 'Close running sessions that have a container engine before replacing an installed version.'
