# Personal, non-commercial Android builds. No deployment or installation.
param(
    [ValidateSet('release', 'debug')]
    [string]$Mode = 'release',
    [Parameter(Mandatory)][string]$AndroidSdk
)

$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $settings = Get-Content -LiteralPath 'firebase.local.json' -Raw | ConvertFrom-Json
    if ($settings.FIREBASE_PROJECT_ID -cne 'chaenggyeotshot') {
        throw 'Expected the existing chaenggyeotshot Firebase project.'
    }
    foreach ($name in 'FIREBASE_API_KEY','FIREBASE_APP_ID','FIREBASE_MESSAGING_SENDER_ID') {
        if ([string]::IsNullOrWhiteSpace($settings.$name)) { throw "Missing $name" }
    }
    $hostName = "$($settings.FIREBASE_PROJECT_ID).web.app"
    $argsForBuild = @(
        'build', 'apk', "--$Mode", '--target=lib/main.dart',
        '--dart-define-from-file=firebase.local.json',
        '--dart-define=USE_AUTH_EMULATOR=false',
        '--dart-define=USE_SHARED_EMULATORS=false',
        '--dart-define=ENABLE_FIREBASE_AI=true',
        '--dart-define=ENABLE_NONCOMMERCIAL_WEATHER=true',
        '--dart-define=ENABLE_SHARED_CHECKLISTS=true',
        "--dart-define=SHARED_INVITE_HOST=$hostName"
    )
    & flutter @argsForBuild
    if ($LASTEXITCODE) { throw 'APK build failed.' }
    $apk = "build/app/outputs/flutter-apk/app-$Mode.apk"
    $tools = Join-Path $AndroidSdk 'build-tools/36.0.0'
    $badging = & "$tools/aapt.exe" dump badging $apk
    if ($LASTEXITCODE -or $badging[0] -notmatch "^package: name='com\.example\.chaenggyeotshot' ") {
        throw 'Unexpected Android application ID.'
    }
    if (($badging -contains 'application-debuggable') -ne ($Mode -eq 'debug')) {
        throw 'Unexpected build mode.'
    }
    $manifest = (& "$tools/aapt.exe" dump xmltree $apk AndroidManifest.xml | Out-String)
    if ($LASTEXITCODE -or !$manifest.Contains('"' + $hostName + '"') -or
        !$manifest.Contains('"/invite/"') -or $manifest.Contains('invite.chaenggyeotshot.invalid')) {
        throw 'Android invite host and Dart configuration must agree.'
    }
    $cert = & "$tools/apksigner.bat" verify --verbose --print-certs $apk
    # The installed personal app uses this certificate. Never generate a substitute.
    $fingerprint = '2dad6383d0d1f2a65f83f702ce02df3750f67fcbc2432739a2187ac1259e52e6'
    if ($LASTEXITCODE -or !($cert -contains "Signer #1 certificate SHA-256 digest: $fingerprint") -or
        !($cert -contains 'Number of signers: 1')) {
        throw 'The APK cannot be verified against the existing phone app signer.'
    }
    $destination = "outputs/chaenggyeotshot-phone-$Mode.apk"
    New-Item -ItemType Directory -Force -Path 'outputs' | Out-Null
    Copy-Item -LiteralPath $apk -Destination $destination
    $hash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash
    if ($hash -ne (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash) {
        throw 'APK copy verification failed.'
    }
    Write-Output "Mode=$Mode | Weather=noncommercial | Firebase AI=on | Shared client=on | Host=$hostName"
    Write-Output "Package and signer verified | Bytes=$((Get-Item -LiteralPath $destination).Length) | SHA256=$hash"
} finally {
    Pop-Location
}
