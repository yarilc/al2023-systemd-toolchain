[CmdletBinding()]
param(
    [string] $Connection
)

$ErrorActionPreference = 'Stop'

$version = '1.0.0'
$image = "localhost/al2023-systemd:$version"
if (-not $env:LOCALAPPDATA) {
    throw 'LOCALAPPDATA is required to write the toolchain recipe.'
}
$recipeDirectory = Join-Path $env:LOCALAPPDATA 'al2023-systemd-toolchain'
$recipePath = Join-Path $recipeDirectory "al2023-systemd-$version.json"

$podman = (Get-Command podman.exe -CommandType Application -ErrorAction Stop).Source
$connectionArgs = @()
if ($Connection) {
    $connectionArgs = @('--connection', $Connection)
}

$engine = & $podman @connectionArgs info --format '{{.Host.OS}} {{.Host.Security.Rootless}}'
if ($LASTEXITCODE -ne 0) {
    throw 'Could not query Podman. Start the Podman Machine and check the selected connection.'
}
if (([string]$engine).Trim() -cne 'linux true') {
    throw 'Select the rootless Linux Podman Machine connection used by the sandbox wrapper.'
}

$containerfile = Join-Path $PSScriptRoot 'Containerfile'
Write-Host "Building $image on the Podman Machine..."
$buildOutput = & $podman @connectionArgs build --quiet --tag $image --file $containerfile $PSScriptRoot
if ($LASTEXITCODE -ne 0) {
    if ($buildOutput) {
        Write-Host ($buildOutput -join [Environment]::NewLine)
    }
    throw "Podman could not build $image. Check the registry and Amazon Linux RPM repository access."
}
$builtId = ([string]($buildOutput | Select-Object -Last 1)).Trim()
if ($builtId -cnotmatch '^(sha256:)?[0-9a-f]{64}$') {
    throw "Podman did not return a full image ID for $image."
}

$inspected = & $podman @connectionArgs image inspect --format '{{.Id}}' $builtId
if ($LASTEXITCODE -ne 0) {
    throw "Podman could not inspect image $builtId."
}
$imageId = 'sha256:' + ([string]$inspected).Trim().Replace('sha256:', '')
if ($imageId -cne ('sha256:' + $builtId.Replace('sha256:', ''))) {
    throw "The inspected image ID does not match build output for $image."
}

$recipe = [ordered]@{
    schema = 2
    name = 'al2023-systemd'
    version = $version
    default = $false
    images = @(@{ local = $imageId; name = $image })
    check = @(
        'podman', 'run', '--rm', '--network=none', '--pull=never',
        '--entrypoint', '/bin/sh', $image, '-ec',
        '. /etc/os-release && test "$ID" = amzn && test "$VERSION_ID" = 2023 && test -x /sbin/init && systemctl --version'
    )
    notes = @(
        'Amazon Linux 2023 systemd target for end-to-end service tests.',
        'Start the registered image with podman run --detach --systemd=always --network=none --pull=never IMAGE.'
    )
}

[IO.Directory]::CreateDirectory($recipeDirectory) | Out-Null
$staged = Join-Path $recipeDirectory ('.al2023-systemd-' + [Guid]::NewGuid().ToString('N') + '.tmp')
try {
    $json = $recipe | ConvertTo-Json -Depth 4
    [IO.File]::WriteAllText($staged, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $staged -Destination $recipePath -Force
} finally {
    [IO.File]::Delete($staged)
}

Write-Output "Built $image ($imageId)."
Write-Output "Recipe: $recipePath"
$quotedRecipePath = "'" + $recipePath.Replace("'", "''") + "'"
Write-Output "codex-container --container-toolchain add $quotedRecipePath"
