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
$mirrorFile = Join-Path (Join-Path $kit 'mirrors') 'al2023.x86_64.json'
$mirrorArm64File = Join-Path (Join-Path $kit 'mirrors') 'al2023.aarch64.json'
$mirrorRevision = '2023.12.20261120-x86_64'
$mirrorArm64Revision = '2023.12.20261120-aarch64'
$expectedCoreUrl = 'https://cdn.amazonlinux.com/al2023/core/guids/ef51fd8bd6ba12e6085fa3ed2bb754469dd5ad019a41a149a7cf0d7741718062/x86_64/'
$expectedBlobUrl = 'https://cdn.amazonlinux.com/al2023/blobstore/'
$onWindows = ([IO.Path]::DirectorySeparatorChar -eq '\')
$tempRoot = if ($env:AL2023_TOOLCHAIN_TEST_TMPDIR) {
    $env:AL2023_TOOLCHAIN_TEST_TMPDIR
} elseif ($env:SANDBOX_TEST_TMPDIR) {
    $env:SANDBOX_TEST_TMPDIR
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
    Confirm-Condition (-not $r.Stdout.Contains('--container-toolchain add')) 'unexpected toolchain hint under -MirrorOnly'
    Confirm-Condition ($r.Stdout.Contains("--container-mirror add '" + $mirrorOut.Replace("'", "''") + "'")) 'missing mirror add hint'
    Confirm-Condition ($r.Stdout.Contains("sandbox-container --container-mirror verify 'al2023'")) 'missing mirror verify'
    Confirm-Condition ($r.Stdout.Contains('.sandbox-mirrors.json')) 'missing non-default activation note'
}

Invoke-TestCase 'aarch64 and arm64 MirrorOnly install exact aarch64 mirror profile' {
    param($work)
    foreach ($requested in @('aarch64', 'arm64')) {
        $outDir = Join-Path $work ('arm-' + $requested)
        $r = Invoke-BuildScript $buildScript ('-Arch ' + $requested + ' -MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir)) @{ PATH = '' }
        Confirm-Condition ($r.Code -eq 0) ('exit ' + $r.Code + ' for ' + $requested + ': ' + $r.Stderr)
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
    Confirm-Condition (-not $r.Stdout.Contains('--container-mirror add')) 'mirror hint not suppressed'

    $rHint = Invoke-BuildScript $buildScript ('-MirrorOnly -RecipeDir ' + (ConvertTo-PsLiteral $outDir) +
        " -MirrorName 'corporate-al2023' -MirrorDefault")
    Confirm-Condition ($rHint.Code -eq 0) ('exit ' + $rHint.Code + ': ' + $rHint.Stderr)
    Confirm-Condition ($rHint.Stdout.Contains("sandbox-container --container-mirror verify 'corporate-al2023'")) 'missing custom verify hint'
    Confirm-Condition (-not $rHint.Stdout.Contains('.sandbox-mirrors.json')) 'unexpected non-default note when -MirrorDefault set'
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

Write-Output ('Summary: ' + $script:Passed + ' passed, ' + $script:Failed + ' failed')
if ($script:Failed -gt 0) { exit 1 }
