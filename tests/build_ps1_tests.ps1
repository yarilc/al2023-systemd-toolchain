# Host unit tests for build.ps1 (Windows PowerShell 5.1, PowerShell 7 on
# Windows, and PowerShell 7 on Linux).
#
# Run from the repository root:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\build_ps1_tests.ps1
#   pwsh -NoProfile -File tests/build_ps1_tests.ps1
Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'

$kit = Split-Path -Parent $PSScriptRoot
$buildScript = Join-Path $kit 'build.ps1'
# The Hull wrappers that the registration hint names, as in build.sh and README.md.
$expectedWrappers = 'hull-core, hull-amber, hull-cobalt, hull-jade, hull-opal, hull-quartz or hull-slate'
$mirrorFile = Join-Path (Join-Path $kit 'mirrors') 'al2023.x86_64.json'
$mirrorArm64File = Join-Path (Join-Path $kit 'mirrors') 'al2023.aarch64.json'
$mirrorRevision = '2023.12.20261219-x86_64'
$mirrorArm64Revision = '2023.12.20261219-aarch64'
$expectedCoreUrl = 'https://cdn.amazonlinux.com/al2023/core/guids/1440aede52946ab4a3801f6faee38c3a0f7e631e4a475c437a9668e9dd2bda76/x86_64/'
$expectedBlobUrl = 'https://cdn.amazonlinux.com/al2023/blobstore/'
$onWindows = ([IO.Path]::DirectorySeparatorChar -eq '\')
$tempRoot = if ($env:AL2023_TOOLCHAIN_TEST_TMPDIR) {
    $env:AL2023_TOOLCHAIN_TEST_TMPDIR
} elseif ($env:HULL_TEST_TMPDIR) {
    $env:HULL_TEST_TMPDIR
} else {
    [IO.Path]::GetTempPath()
}

if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $psExe = Join-Path $PSHOME 'powershell.exe'
} else {
    $psExe = (Get-Process -Id $PID).Path
}

$script:Passed = 0
$script:Failed = 0

function ConvertTo-PsLiteral([string]$Value) {
    return "'" + $Value.Replace("'", "''") + "'"
}

function Invoke-BuildScript([string]$ScriptPath, [string]$ArgExpr, [hashtable]$EnvOverrides = @{}) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.WorkingDirectory = Split-Path -Parent $ScriptPath
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $cmd = '& ' + (ConvertTo-PsLiteral $ScriptPath) + ' ' + $ArgExpr + '; exit $LASTEXITCODE'
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    if ($onWindows) {
        $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand ' + $encoded
    } else {
        $psi.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + $encoded
    }

    foreach ($key in $EnvOverrides.Keys) {
        if ($null -eq $EnvOverrides[$key]) {
            if ($psi.EnvironmentVariables.ContainsKey($key)) {
                $psi.EnvironmentVariables.Remove($key)
            }
        } else {
            $psi.EnvironmentVariables[$key] = [string]$EnvOverrides[$key]
        }
    }

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    return [pscustomobject]@{
        Code = $proc.ExitCode
        Stdout = $stdout
        Stderr = $stderr
    }
}

function Confirm-Condition([bool]$Condition, [string]$Message) {
    if (-not $Condition) {
        throw ('Assertion failed: ' + $Message)
    }
}

function Confirm-ByteEqual([byte[]]$Left, [byte[]]$Right, [string]$Message) {
    Confirm-Condition ($Left.Length -eq $Right.Length) ($Message + ' (length mismatch)')
    for ($i = 0; $i -lt $Left.Length; $i++) {
        if ($Left[$i] -ne $Right[$i]) {
            throw ('Assertion failed: ' + $Message + ' (first diff at byte ' + $i + ')')
        }
    }
}

function Invoke-TestCase([string]$Title, [scriptblock]$Body) {
    $work = Join-Path $tempRoot ('al2023-tc-ps1-' + [Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($work)
    try {
        & $Body $work
        $script:Passed++
        Write-Output ('PASS: ' + $Title)
    } catch {
        $script:Failed++
        [Console]::Error.WriteLine('FAIL: ' + $Title + ' -- ' + $_.Exception.Message)
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$expectedMirror = [IO.File]::ReadAllBytes($mirrorFile)
$expectedArm64Mirror = [IO.File]::ReadAllBytes($mirrorArm64File)

Invoke-TestCase 'MirrorOnly default install writes exact AL2023 mirror file without Podman' {
    param($work)
    $localAppData = Join-Path $work 'LocalAppData'
    $r = Invoke-BuildScript $buildScript '-Arch x86_64 -MirrorOnly' @{ LOCALAPPDATA = $localAppData; PATH = '' }
    Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
    $outDir = Join-Path $localAppData 'al2023-systemd-toolchain'
    $mirrorOut = Join-Path $outDir ('al2023-mirror-' + $mirrorRevision + '.json')
    Confirm-ByteEqual ([IO.File]::ReadAllBytes($mirrorOut)) $expectedMirror 'mirror bytes differ'
    $files = @(Get-ChildItem -LiteralPath $outDir -Force | ForEach-Object { $_.Name })
    Confirm-Condition ($files.Count -eq 1) ('unexpected file count: ' + ($files -join ', '))
    Confirm-Condition (-not $r.Stdout.Contains('--hull-toolchain add')) 'unexpected toolchain hint under -MirrorOnly'
    Confirm-Condition ($r.Stdout.Contains("--hull-mirror add '" + $mirrorOut.Replace("'", "''") + "'")) 'missing mirror add hint'
    Confirm-Condition ($r.Stdout.Contains("hull-core --hull-mirror verify 'al2023'")) 'missing mirror verify'
    Confirm-Condition ($r.Stdout.Contains('.hull-mirrors.json')) 'missing non-default activation note'
}

Invoke-TestCase 'aarch64 and arm64 MirrorOnly install exact aarch64 mirror profile' {
    param($work)
    foreach ($requested in @('aarch64', 'arm64')) {
        $outDir = Join-Path $work ('arm-' + $requested)
        $r = Invoke-BuildScript $buildScript ('-Arch ' + $requested + ' -MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir)) @{ PATH = '' }
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ' for ' + $requested + ': ' + $r.Stderr)
        Confirm-Condition ($r.Stdout.Contains('Register and verify the Amazon Linux 2023 RPM mirror profile from PowerShell with any sandbox wrapper (' + $expectedWrappers + ')')) 'registration hint does not name all seven Hull wrappers'
        $mirrorOut = Join-Path $outDir ('al2023-mirror-' + $mirrorArm64Revision + '.json')
        Confirm-ByteEqual ([IO.File]::ReadAllBytes($mirrorOut)) $expectedArm64Mirror ('aarch64 mirror bytes differ for ' + $requested)
        Confirm-Condition ($r.Stdout.Contains('(aarch64;')) ('missing aarch64 in stdout: ' + $r.Stdout)
    }
}

Invoke-TestCase 'Unsupported architectures fail before invoking Podman or writing' {
    param($work)
    foreach ($badArch in @('riscv64', 'ppc64le')) {
        $outDir = Join-Path $work ('arch-' + $badArch)
        $r = Invoke-BuildScript $buildScript ('-Arch ' + $badArch + ' -MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir)) @{ PATH = '' }
        Confirm-Condition ($r.Code -ne 0) ('expected failure for ' + $badArch)
        Confirm-Condition ($r.Stderr.Contains('aarch64')) ('aarch64 not listed: ' + $r.Stderr)
        Confirm-Condition ($r.Stderr.Contains('x86_64')) ('x86_64 not listed: ' + $r.Stderr)
        Confirm-Condition (-not (Test-Path -LiteralPath $outDir)) ('created directory on failure for ' + $badArch)
    }
}

Invoke-TestCase 'Custom -RecipeDir with spaces and apostrophe quotes properly' {
    param($work)
    $outDir = Join-Path $work "operator's al2023 dir"
    $r = Invoke-BuildScript $buildScript ('-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir))
    Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
    Confirm-Condition (Test-Path -LiteralPath (Join-Path $outDir ('al2023-mirror-' + $mirrorRevision + '.json')) -PathType Leaf) 'mirror missing'
    Confirm-Condition ($r.Stdout.Contains("operator''s al2023 dir")) ('apostrophe not doubled: ' + $r.Stdout)
}

Invoke-TestCase 'Atomic reinstall replaces stale mirror file cleanly' {
    param($work)
    $outDir = Join-Path $work 'out'
    [void][IO.Directory]::CreateDirectory($outDir)
    $mirrorOut = Join-Path $outDir ('al2023-mirror-' + $mirrorRevision + '.json')
    [IO.File]::WriteAllText($mirrorOut, '{"stale": true}')
    $r = Invoke-BuildScript $buildScript ('-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir))
    Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
    Confirm-ByteEqual ([IO.File]::ReadAllBytes($mirrorOut)) $expectedMirror 'mirror stale'
    $files = @(Get-ChildItem -LiteralPath $outDir -Force | ForEach-Object { $_.Name })
    Confirm-Condition ($files.Count -eq 1) ('leftover files: ' + ($files -join ', '))
}

Invoke-TestCase 'Inside-kit -RecipeDir is refused before writing' {
    foreach ($bad in @($kit, (Join-Path $kit 'nested-out'))) {
        $r = Invoke-BuildScript $buildScript ('-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $bad))
        Confirm-Condition ($r.Code -ne 0) ('expected refusal for ' + $bad)
        Confirm-Condition ($r.Stderr.Contains('inside the kit')) ('missing reason: ' + $r.Stderr)
    }
}

if ($onWindows) {
    Invoke-TestCase 'UNC -RecipeDir is refused on Windows' {
        $r = Invoke-BuildScript $buildScript "-MirrorOnly -RecipeDir '\\server\share\al2023-recipes'"
        Confirm-Condition ($r.Code -ne 0) 'expected refusal for UNC path'
        Confirm-Condition ($r.Stderr.Contains('drive letter')) ('missing drive-letter diagnostic: ' + $r.Stderr)
    }
}

Invoke-TestCase 'Kit cloned directly under home parent uses tests directory for registration' {
    param($work)
    $fakeHome = Join-Path $work 'home'
    $kitCopy = Join-Path $fakeHome 'al2023-systemd-toolchain'
    $mirrorsCopy = Join-Path $kitCopy 'mirrors'
    $testsCopy = Join-Path $kitCopy 'tests'
    [void][IO.Directory]::CreateDirectory($mirrorsCopy)
    [void][IO.Directory]::CreateDirectory($testsCopy)
    Copy-Item -LiteralPath $buildScript -Destination (Join-Path $kitCopy 'build.ps1')
    Copy-Item -LiteralPath $mirrorFile -Destination (Join-Path $mirrorsCopy 'al2023.x86_64.json')
    Copy-Item -LiteralPath $mirrorArm64File -Destination (Join-Path $mirrorsCopy 'al2023.aarch64.json')
    $localAppData = Join-Path (Join-Path $fakeHome 'AppData') 'Local'
    $r = Invoke-BuildScript (Join-Path $kitCopy 'build.ps1') '-Arch x86_64 -MirrorOnly' @{ LOCALAPPDATA = $localAppData }
    Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
    $expectedLoc = "Set-Location -LiteralPath '" + $testsCopy.Replace("'", "''") + "'"
    Confirm-Condition ($r.Stdout.Contains($expectedLoc)) ('expected tests register dir: ' + $r.Stdout)
}

Invoke-TestCase 'Kit placed directly under home without tests directory is refused before writing' {
    param($work)
    $fakeHome = Join-Path $work 'home'
    $kitCopy = Join-Path $fakeHome 'al2023-systemd-toolchain-v1.1.0'
    $mirrorsCopy = Join-Path $kitCopy 'mirrors'
    [void][IO.Directory]::CreateDirectory($mirrorsCopy)
    Copy-Item -LiteralPath $buildScript -Destination (Join-Path $kitCopy 'build.ps1')
    Copy-Item -LiteralPath $mirrorFile -Destination (Join-Path $mirrorsCopy 'al2023.x86_64.json')
    Copy-Item -LiteralPath $mirrorArm64File -Destination (Join-Path $mirrorsCopy 'al2023.aarch64.json')
    $localAppData = Join-Path (Join-Path $fakeHome 'AppData') 'Local'
    $r = Invoke-BuildScript (Join-Path $kitCopy 'build.ps1') '-Arch x86_64 -MirrorOnly' @{ LOCALAPPDATA = $localAppData }
    Confirm-Condition ($r.Code -ne 0) 'expected refusal without a tests directory'
    $expected = 'the kit has no tests directory (' + (Join-Path $kitCopy 'tests') + '); move the kit into a subdirectory such as C:\Kits\ and run the build again'
    Confirm-Condition ($r.Stderr.Contains($expected)) ('missing relocation guidance: ' + $r.Stderr)
    Confirm-Condition (-not (Test-Path -LiteralPath (Join-Path $localAppData 'al2023-systemd-toolchain'))) 'recipe directory written'
}

Invoke-TestCase 'Custom -MirrorName, -MirrorDefault, and -NoRegisterHint preserve al2023-cdn layout and artifact_bases' {
    param($work)
    $outDir = Join-Path $work 'custom-mirror'
    $argsExpr = '-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir) +
        " -MirrorName 'corporate-al2023' -MirrorDefault -NoRegisterHint"
    $r = Invoke-BuildScript $buildScript $argsExpr
    Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
    $mirrorOut = Join-Path $outDir ('corporate-al2023-mirror-' + $mirrorRevision + '.json')
    Confirm-Condition (Test-Path -LiteralPath $mirrorOut -PathType Leaf) 'custom mirror file missing'
    $raw = [IO.File]::ReadAllBytes($mirrorOut)
    Confirm-Condition (-not ($raw.Length -ge 3 -and $raw[0] -eq 0xEF -and $raw[1] -eq 0xBB -and $raw[2] -eq 0xBF)) 'UTF-8 BOM present'
    Confirm-Condition (-not ($raw -contains 13)) 'CRLF found in mirror JSON'
    $parsed = [Text.Encoding]::UTF8.GetString($raw) | ConvertFrom-Json
    Confirm-Condition (($parsed.name -eq 'corporate-al2023') -and ($parsed.revision -eq $mirrorRevision) -and ($parsed.default -eq $true)) 'custom fields mismatch'
    $upstreams = @($parsed.upstreams)
    Confirm-Condition ($upstreams.Count -eq 1) ('expected 1 upstream, got ' + $upstreams.Count)
    Confirm-Condition ($upstreams[0].id -eq 'core' -and $upstreams[0].ecosystem -eq 'rpm' -and $upstreams[0].base_url -eq $expectedCoreUrl) 'core upstream mismatch'
    Confirm-Condition ($upstreams[0].layout -eq 'al2023-cdn') 'layout al2023-cdn not preserved'
    $artifacts = @($upstreams[0].artifact_bases)
    Confirm-Condition ($artifacts.Count -eq 1 -and $artifacts[0].base_url -eq $expectedBlobUrl) 'blobstore artifact_bases mismatch'
    Confirm-Condition (-not $r.Stdout.Contains('--hull-mirror add')) 'mirror hint not suppressed'

    $rHint = Invoke-BuildScript $buildScript ('-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir) +
        " -MirrorName 'corporate-al2023' -MirrorDefault")
    Confirm-Condition ($rHint.Code -eq 0) ('exit ' + $rHint.Code + ': ' + $rHint.Stderr)
    Confirm-Condition ($rHint.Stdout.Contains("hull-core --hull-mirror verify 'corporate-al2023'")) 'missing custom verify hint'
    Confirm-Condition (-not $rHint.Stdout.Contains('.hull-mirrors.json')) 'unexpected non-default note when -MirrorDefault set'
}

Invoke-TestCase 'Invalid -MirrorName is rejected before invoking Podman or writing' {
    param($work)
    foreach ($bad in @('BadName', '', '../escape', 'my al2023')) {
        $outDir = Join-Path $work ('bad-' + [Guid]::NewGuid().ToString('N'))
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $outDir) +
            ' -MirrorName ' + (ConvertTo-PsLiteral $bad)) @{ PATH = '' }
        Confirm-Condition ($r.Code -ne 0) ('expected rejection for ' + $bad)
        Confirm-Condition ($r.Stderr.Contains('-MirrorName')) ('wrong diagnostic for ' + $bad + ': ' + $r.Stderr)
        Confirm-Condition (-not (Test-Path -LiteralPath $outDir)) ('wrote dir on failure for ' + $bad)
    }
}

Invoke-TestCase 'Missing podman.exe fails cleanly before writing anything on full build' {
    param($work)
    $outDir = Join-Path $work 'no-podman'
    $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $outDir)) @{ PATH = '' }
    Confirm-Condition ($r.Code -ne 0) 'expected failure when podman.exe is absent'
    Confirm-Condition ($r.Stderr.Contains('podman.exe')) ('missing podman.exe diagnostic: ' + $r.Stderr)
    Confirm-Condition (-not (Test-Path -LiteralPath $outDir)) 'wrote dir when podman.exe missing'
}

# Machine lease cases (README.md, Windows): a fake podman.exe answers machine list,
# inspect, start, stop and ssh from state files, and its ssh writes the recipe the
# machine's build.sh would write. A script can stand in for podman.exe only outside
# Windows, so these cases run with PowerShell 7 on Linux or macOS.
$fakePodmanExe = @'
#!/bin/sh
state="$FAKE_STATE_DIR"
printf '%s\n' "$*" >> "$state/calls"
if [ -n "${CONTAINER_HOST:-}${CONTAINER_CONNECTION:-}${DOCKER_HOST:-}" ]; then
    printf 'connection variables reached podman.exe\n' >> "$state/calls"
fi
case "$1 $2" in
    'machine list')
        sep=''
        printf '['
        for f in "$state"/machines/*; do
            [ -e "$f" ] || continue
            name=$(basename "$f"); value=$(cat "$f"); running=false; starting=false
            [ "$value" = running ] && running=true
            [ "$value" = starting ] && starting=true
            printf '%s{"Name":"%s","Running":%s,"Starting":%s}' "$sep" "$name" "$running" "$starting"
            sep=','
        done
        printf ']\n' ;;
    'machine inspect')
        [ -e "$state/machines/$3" ] || { echo 'Error: VM does not exist' >&2; exit 125; }
        rootful=false
        [ -e "$state/rootful-$3" ] && rootful=true
        printf '[{"Name":"%s","Rootful":%s}]\n' "$3" "$rootful" ;;
    'machine start')
        echo running > "$state/machines/$3" ;;
    'machine stop')
        if [ -e "$state/stop-fail" ]; then echo 'Error: boom' >&2; exit 125; fi
        echo stopped > "$state/machines/$3" ;;
    'machine ssh')
        [ "$(cat "$state/machines/$3")" = running ] || { echo "machine $3 is not running" >&2; exit 125; }
        if [ -n "${FAKE_SSH_STATUS:-}" ]; then exit "$FAKE_SSH_STATUS"; fi
        dir=$(printf '%s\n' "$4" | sed -n "s/.*--recipe-dir '\([^']*\)'.*/\1/p")
        mkdir -p "$dir"
        id=$(printf 'ab%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32)
        printf '{"schema":2,"name":"al2023-systemd","version":"1.1.0","default":false,"images":[{"local":"sha256:%s","name":"localhost/al2023-systemd:1.1.0"}],"registries":["al2023"],"check":["true"],"notes":["n"]}\n' "$id" > "$dir/al2023-systemd-1.1.0.json" ;;
    *)
        exit 1 ;;
esac
'@

function Initialize-MachineCase([string]$Work, [hashtable]$Machines) {
    $bin = Join-Path $Work 'bin'
    $state = Join-Path $Work 'state'
    [void][IO.Directory]::CreateDirectory($bin)
    [void][IO.Directory]::CreateDirectory((Join-Path $state 'machines'))
    $fake = Join-Path $bin 'podman.exe'
    [IO.File]::WriteAllText($fake, $fakePodmanExe.Replace("`r`n", "`n"))
    & chmod 0755 $fake
    foreach ($name in $Machines.Keys) {
        [IO.File]::WriteAllText((Join-Path (Join-Path $state 'machines') $name), $Machines[$name] + "`n")
    }
    [IO.File]::WriteAllText((Join-Path $state 'calls'), '')
    $localAppData = Join-Path $Work 'localappdata'
    [void][IO.Directory]::CreateDirectory($localAppData)
    return [pscustomobject]@{
        State = $state
        Recipes = (Join-Path $Work 'recipes')
        Sessions = [IO.Path]::Combine($localAppData, 'hull', 'machines', 'hull', 'sessions')
        Env = @{
            PATH = ($bin + [IO.Path]::PathSeparator + $env:PATH)
            FAKE_STATE_DIR = $state
            LOCALAPPDATA = $localAppData
            HULL_CORE_WINDOWS_MACHINE = $null
            CONTAINER_HOST = 'tcp://127.0.0.1:9999'
        }
    }
}

function Get-MachineState($Case, [string]$Name) {
    return ([IO.File]::ReadAllText((Join-Path (Join-Path $Case.State 'machines') $Name))).Trim()
}

function Get-MachineCall($Case) {
    return @(Get-Content -LiteralPath (Join-Path $Case.State 'calls') | ForEach-Object { [string]$_ })
}

function Get-CallVerb($Case) {
    return @(Get-MachineCall $Case | ForEach-Object { (@($_ -split ' ') | Select-Object -First 3) -join ' ' })
}

if ($onWindows) {
    Write-Output 'SKIP: machine lease cases need PowerShell 7 outside Windows (a script cannot stand in for podman.exe)'
} else {
    Invoke-TestCase 'Stopped hull machine is started for the build and stopped after' {
        param($work)
        $case = Initialize-MachineCase $work @{ hull = 'stopped' }
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
        Confirm-Condition ($r.Stdout.Contains('Register the toolchain from PowerShell with any sandbox wrapper (' + $expectedWrappers + ')')) 'registration hint does not name all seven Hull wrappers'
        $verbs = Get-CallVerb $case
        $expected = @('machine list --format', 'machine inspect hull', 'machine start hull', 'machine ssh hull',
            'machine stop hull')
        Confirm-Condition (($verbs -join '|') -ceq ($expected -join '|')) ('podman.exe calls: ' + ($verbs -join '|'))
        Confirm-Condition (-not ((Get-MachineCall $case) -contains 'connection variables reached podman.exe')) 'connection variables reached podman.exe'
        Confirm-Condition ((Get-MachineState $case 'hull') -ceq 'stopped') 'machine left running'
        Confirm-Condition (@([IO.Directory]::GetFiles($case.Sessions, '*.lock')).Count -eq 0) 'session file left behind'
        Confirm-Condition ($r.Stdout.Contains('--hull-toolchain add')) ('no registration command: ' + $r.Stdout)
    }

    Invoke-TestCase 'Foreign session file keeps the machine running' {
        param($work)
        $case = Initialize-MachineCase $work @{ hull = 'running' }
        [void][IO.Directory]::CreateDirectory($case.Sessions)
        $held = New-Object IO.FileStream((Join-Path $case.Sessions 'wrapper.lock'), [IO.FileMode]::CreateNew,
            [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
        try {
            $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        } finally {
            $held.Dispose()
        }
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
        $verbs = Get-CallVerb $case
        Confirm-Condition (-not ($verbs -contains 'machine start hull')) 'started a running machine'
        Confirm-Condition (-not ($verbs -contains 'machine stop hull')) 'stopped the machine under a wrapper session'
        Confirm-Condition ((Get-MachineState $case 'hull') -ceq 'running') 'machine stopped'
    }

    Invoke-TestCase 'Another running Podman machine is refused before the build' {
        param($work)
        $case = Initialize-MachineCase $work @{ hull = 'stopped'; 'podman-machine-default' = 'running' }
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -ne 0) 'expected a refusal'
        Confirm-Condition ($r.Stderr.Contains('another Podman machine (podman-machine-default) is running')) ('refusal: ' + $r.Stderr)
        Confirm-Condition ($r.Stderr.Contains('podman machine stop podman-machine-default')) ('stop guidance: ' + $r.Stderr)
        $verbs = Get-CallVerb $case
        Confirm-Condition (($verbs -join '|') -ceq 'machine list --format') ('podman.exe calls: ' + ($verbs -join '|'))
        Confirm-Condition ((Get-MachineState $case 'podman-machine-default') -ceq 'running') 'stopped the other machine'
        Confirm-Condition (-not $r.Stdout.Contains('--hull-toolchain add')) 'printed a registration command'
    }

    Invoke-TestCase 'Missing or rootful machine is refused before it starts' {
        param($work)
        $case = Initialize-MachineCase $work @{}
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -ne 0) 'expected a refusal for a missing machine'
        Confirm-Condition ($r.Stderr.Contains('the Podman machine hull does not exist')) ('missing: ' + $r.Stderr)
        Confirm-Condition ($r.Stderr.Contains('--hull-install')) ('setup guidance: ' + $r.Stderr)
        [IO.File]::WriteAllText((Join-Path (Join-Path $case.State 'machines') 'hull'), "stopped`n")
        [IO.File]::WriteAllText((Join-Path $case.State 'rootful-hull'), '')
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -ne 0) 'expected a refusal for a rootful machine'
        Confirm-Condition ($r.Stderr.Contains('must use rootless Podman')) ('rootful: ' + $r.Stderr)
        Confirm-Condition (-not ((Get-CallVerb $case) -contains 'machine start hull')) 'started a refused machine'
    }

    Invoke-TestCase '-Machine takes precedence over HULL_CORE_WINDOWS_MACHINE' {
        param($work)
        $case = Initialize-MachineCase $work @{ dev = 'stopped'; other = 'stopped' }
        $case.Env['HULL_CORE_WINDOWS_MACHINE'] = 'dev'
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
        Confirm-Condition ((Get-CallVerb $case) -contains 'machine ssh dev') 'variable not used'
        [IO.File]::WriteAllText((Join-Path $case.State 'calls'), '')
        $r = Invoke-BuildScript $buildScript ('-Machine other -RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
        $verbs = Get-CallVerb $case
        Confirm-Condition ($verbs -contains 'machine ssh other') ('option not used: ' + ($verbs -join '|'))
        Confirm-Condition (-not ($verbs -contains 'machine ssh dev')) 'variable won over the option'
        $r = Invoke-BuildScript $buildScript ('-Machine ''bad name'' -RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -ne 0) 'accepted an invalid machine name'
    }

    Invoke-TestCase 'Failed build leaves the lease and stops the machine' {
        param($work)
        $case = Initialize-MachineCase $work @{ hull = 'stopped' }
        $case.Env['FAKE_SSH_STATUS'] = '3'
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -ne 0) 'expected a failure'
        Confirm-Condition ($r.Stderr.Contains('the build in the Podman machine failed')) ('failure: ' + $r.Stderr)
        Confirm-Condition ((Get-CallVerb $case)[-1] -ceq 'machine stop hull') 'machine not stopped after the failure'
        Confirm-Condition (@([IO.Directory]::GetFiles($case.Sessions, '*.lock')).Count -eq 0) 'session file left behind'
        Confirm-Condition (-not $r.Stdout.Contains('--hull-toolchain add')) 'printed a registration command'
    }

    Invoke-TestCase 'A failed stop is a warning' {
        param($work)
        $case = Initialize-MachineCase $work @{ hull = 'stopped' }
        [IO.File]::WriteAllText((Join-Path $case.State 'stop-fail'), '')
        $r = Invoke-BuildScript $buildScript ('-RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
        Confirm-Condition ($r.Stderr.Contains('warning: cannot stop the Podman machine hull: Error: boom')) ('warning: ' + $r.Stderr)
        Confirm-Condition ($r.Stdout.Contains('--hull-toolchain add')) 'no registration command'
    }

    Invoke-TestCase 'MirrorOnly makes no podman.exe call' {
        param($work)
        $case = Initialize-MachineCase $work @{ hull = 'stopped' }
        $r = Invoke-BuildScript $buildScript ('-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $case.Recipes)) $case.Env
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ': ' + $r.Stderr)
        Confirm-Condition (@(Get-MachineCall $case).Count -eq 0) 'called podman.exe'
        Confirm-Condition (-not [IO.Directory]::Exists($case.Sessions)) 'created a lease'
    }
}

Write-Output ('Summary: ' + $script:Passed + ' passed, ' + $script:Failed + ' failed')
if ($script:Failed -gt 0) { exit 1 }
