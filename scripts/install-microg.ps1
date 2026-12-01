# install-microg.ps1
# Installs microG on Infinity-X (or any LineageOS-based GSI with MicrogUtils).
#
#   pwsh -File scripts/install-microg.ps1
#
# Why this works without patching the ROM:
#   Infinity-X's frameworks_base carries LineageOS's key-pinned microG spoofing
#   (com.android.internal.content.MicrogUtils + JNI + PackageManager hooks). The framework
#   trusts any package named com.google.android.gms / com.android.vending that is signed
#   with microG's official key. `android.permission.FAKE_PACKAGE_SIGNATURE` is absent
#   because that design does not use it - do not look for it.
#
# Result on Infinity-X 4.2 / Android 17 (2026-12-01): microG self-check all green,
# "System spoofs signature" ticked.

$ErrorActionPreference = 'Continue'

$cache = Join-Path $PSScriptRoot '..\microg'
New-Item -ItemType Directory -Path $cache -Force | Out-Null

function Get-LatestAsset($repo, $pattern) {
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" `
        -Headers @{ 'User-Agent' = 'vegas26-microg' } -TimeoutSec 30
    $asset = $rel.assets | Where-Object { $_.name -match $pattern } | Select-Object -First 1
    if (-not $asset) { throw "no asset matching $pattern in $repo" }
    $out = Join-Path $cache $asset.name
    if (-not (Test-Path $out)) {
        Write-Output ("  downloading " + $asset.name + "  " + [math]::Round($asset.size/1MB,1) + " MB")
        curl.exe -L --fail --retry 2 -o $out $asset.browser_download_url | Out-Null
    }
    return $out
}

Write-Output "== microG APKs (official, signed with microG's key) =="
$gms  = Get-LatestAsset 'microg/GmsCore'  '^com\.google\.android\.gms-.*\.apk$'
$fake = Get-LatestAsset 'microg/GmsCore'  '^com\.android\.vending-.*\.apk$'
$gsf  = Get-LatestAsset 'microg/GsfProxy' '^GsfProxy\.apk$'

Write-Output "== install =="
& adb install -r $gms  | Select-Object -Last 1
& adb install -r $fake | Select-Object -Last 1
# GsfProxy targets SDK 23; Android 14+ refuses it without this flag.
& adb install -r --bypass-low-target-sdk-block $gsf | Select-Object -Last 1

Write-Output "== grant runtime permissions =="
$perms = @(
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.ACCESS_BACKGROUND_LOCATION',
    'android.permission.READ_EXTERNAL_STORAGE',
    'android.permission.WRITE_EXTERNAL_STORAGE',
    'android.permission.READ_CONTACTS',
    'android.permission.GET_ACCOUNTS',
    'android.permission.READ_PHONE_STATE',
    'android.permission.POST_NOTIFICATIONS'
)
foreach ($p in $perms) {
    $r = adb shell "pm grant com.google.android.gms $p" 2>&1
    if ($r) { Write-Output ("  " + $p + " -> " + (($r -join ' ') -replace '\s+',' ')) }
}

Write-Output ""
Write-Output "== done =="
Write-Output "Verify: open 'microG Settings' -> Self-Check."
Write-Output "Expected: 'System spoofs signature' and 'microG Services Framework installed' ticked."
Write-Output "Then grant location access in microG -> Location if you use network location."
