param([Parameter(Mandatory = $true)][string] $GoogleServicesJson)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$settings = Get-Content -LiteralPath $GoogleServicesJson -Raw -Encoding utf8 | ConvertFrom-Json
$clients = @($settings.client | Where-Object {
    $_.client_info.android_client_info.package_name -eq 'com.example.chaenggyeotshot'
})
if ($clients.Count -ne 1) {
    throw 'com.example.chaenggyeotshot Android 앱 설정을 하나 찾을 수 있어야 합니다.'
}
$client = $clients[0]
$config = [ordered]@{
    FIREBASE_API_KEY = [string]$client.api_key[0].current_key
    FIREBASE_APP_ID = [string]$client.client_info.mobilesdk_app_id
    FIREBASE_MESSAGING_SENDER_ID = [string]$settings.project_info.project_number
    FIREBASE_PROJECT_ID = [string]$settings.project_info.project_id
}
foreach ($value in $config.Values) {
    if ([string]::IsNullOrWhiteSpace($value)) { throw 'Firebase 설정에 필수 값이 없습니다.' }
}
$destination = Join-Path $projectRoot 'firebase.local.json'
if (Test-Path -LiteralPath $destination) {
    throw 'firebase.local.json이 이미 있습니다. 기존 설정을 확인한 뒤 파일 이름을 변경하고 다시 실행하세요.'
}
$config | ConvertTo-Json | Set-Content -LiteralPath $destination -Encoding utf8
Write-Output 'firebase.local.json 생성 완료. README의 실행 명령을 사용하세요.'
