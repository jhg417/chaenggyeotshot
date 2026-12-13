param(
    [string] $JavaHome,
    [string] $CliJs,
    [switch] $Test
)

$ErrorActionPreference = 'Stop'
$work = Join-Path (Split-Path -Parent $PSScriptRoot) 'work/shared-checklist-emulator'
New-Item -ItemType Directory -Force -Path $work | Out-Null

$previousCI = $env:CI
$previousConfigHome = $env:XDG_CONFIG_HOME
$previousEmulatorPath = $env:FIREBASE_EMULATORS_PATH
$previousNpmCache = $env:npm_config_cache
$previousJavaHome = $env:JAVA_HOME
$previousPath = $env:PATH

$env:CI = '1'
$env:XDG_CONFIG_HOME = Join-Path $work 'config'
$env:FIREBASE_EMULATORS_PATH = Join-Path $work 'emulators'
$env:npm_config_cache = Join-Path (Split-Path -Parent $work) 'npm-cache'

if ($JavaHome) {
    $env:JAVA_HOME = (Resolve-Path -LiteralPath $JavaHome).Path
    $env:PATH = "$(Join-Path $env:JAVA_HOME 'bin');$env:PATH"
}
if ($CliJs) {
    $CliJs = (Resolve-Path -LiteralPath $CliJs).Path
}
$arguments = @(
    '--config', 'firebase.json',
    '--project', 'demo-chaenggyeotshot-share',
    '--only', 'auth,firestore,hosting',
    '--non-interactive'
)

Push-Location $PSScriptRoot
try {
    if ($Test) {
        $arguments = @('emulators:exec') + $arguments + @('node --test test/emulator.test.cjs')
    } else {
        $arguments = @('emulators:start') + $arguments
    }
    if ($CliJs) {
        node $CliJs @arguments
    } else {
        npx.cmd --yes firebase-tools@15.34.2 @arguments
    }
    $exitCode = $LASTEXITCODE
}
finally {
    Pop-Location
    $env:CI = $previousCI
    $env:XDG_CONFIG_HOME = $previousConfigHome
    $env:FIREBASE_EMULATORS_PATH = $previousEmulatorPath
    $env:npm_config_cache = $previousNpmCache
    $env:JAVA_HOME = $previousJavaHome
    $env:PATH = $previousPath
}
exit $exitCode
