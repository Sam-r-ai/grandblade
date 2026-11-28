# Builds and tests the GrandBladeCore package on Windows with the Swift toolchain.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\swift-core.ps1          # build + test
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\swift-core.ps1 build    # build only
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\swift-core.ps1 version  # toolchain check
#
# The Swift installer puts its folders on the *user* PATH and sets SDKROOT, but a shell that was
# started before the install (or a tool that inherits an old environment) does not see them.
# This script reads the persisted values from the registry so it works from any shell.

param([string]$Action = 'test')
$ErrorActionPreference = 'Stop'

$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
$userPath    = [Environment]::GetEnvironmentVariable('Path', 'User')
$env:Path    = "$machinePath;$userPath"
$sdk = [Environment]::GetEnvironmentVariable('SDKROOT', 'User')
if (-not $sdk) { $sdk = [Environment]::GetEnvironmentVariable('SDKROOT', 'Machine') }
if ($sdk) { $env:SDKROOT = $sdk }

$swift = Get-Command swift -ErrorAction SilentlyContinue
if (-not $swift) {
    Write-Error 'Swift toolchain not found. Install it with: winget install --id Swift.Toolchain -e'
}

$repo = Split-Path -Parent $PSScriptRoot
$pkg  = Join-Path $repo 'Packages\GrandBladeCore'

switch ($Action) {
    'version' { & swift --version; exit $LASTEXITCODE }
    'build'   { & swift build --package-path $pkg; exit $LASTEXITCODE }
    'test'    {
        & swift build --package-path $pkg
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        & swift test --package-path $pkg
        exit $LASTEXITCODE
    }
    default   { Write-Error "Unknown action '$Action'. Use test, build or version." }
}
