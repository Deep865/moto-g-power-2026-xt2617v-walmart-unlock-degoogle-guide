# check-gsi-updates.ps1
# Compare what is installed on the phone against the latest upstream GSI releases.
#
#   pwsh -File scripts/check-gsi-updates.ps1
#
# Uses `gh` (authenticated) so it does not burn GitHub's anonymous API quota.
# Requires: gh, adb.  Read-only: it downloads nothing and changes nothing.

$repos = [ordered]@{
    'Infinity-X'     = 'Doze-off/ProjectInfinity-X_gsi'
    'Voltage'        = 'Doze-off/voltage_a16_treble'
    'AOSP'           = 'ponces/treble_aosp'
    'LineageOS GSI'  = 'MisterZtr/LineageOS_gsi'
    'SuperiorOS'     = 'ChonDoit/treble_superior_patches'
    'PixelOS'        = 'mytja/treble_pixelos'
}

Write-Output "== installed =="
$connected = ((adb devices 2>$null) -join "`n") -match '\tdevice'
if ($connected) {
    $model   = (adb shell getprop ro.product.model 2>$null) -join ''
    $release = (adb shell getprop ro.build.version.release 2>$null) -join ''
    $build   = (adb shell getprop ro.build.display.id 2>$null) -join ''
    $lineage = (adb shell getprop ro.lineage.version 2>$null) -join ''
    $inf     = (adb shell getprop ro.infinity.android.version 2>$null) -join ''
    $infDate = (adb shell getprop ro.infinity.build.date 2>$null) -join ''

    Write-Output ("  model      : " + $model.Trim())
    Write-Output ("  android    : " + $release.Trim())
    Write-Output ("  build      : " + $build.Trim())
    if ($lineage.Trim()) { Write-Output ("  lineage    : " + $lineage.Trim()) }
    if ($inf.Trim())     { Write-Output ("  infinity   : " + $inf.Trim() + "  " + $infDate.Trim()) }
} else {
    Write-Output "  (no adb device - showing upstream only)"
}

Write-Output ""
Write-Output "== upstream latest =="
foreach ($name in $repos.Keys) {
    $repo = $repos[$name]
    try {
        $rel = gh api "repos/$repo/releases/latest" 2>$null | ConvertFrom-Json
        if (-not $rel) { throw 'no release' }
        Write-Output ("{0,-14} {1,-18} {2}" -f $name, $rel.tag_name, $rel.published_at)
        $rel.assets | Where-Object { $_.name -match 'arm64' } | Select-Object -First 4 | ForEach-Object {
            Write-Output ("               " + $_.name + "   " + [math]::Round($_.size / 1MB) + " MB")
        }
    } catch {
        Write-Output ("{0,-14} could not query: {1}" -f $name, $_.Exception.Message)
    }
}

Write-Output ""
Write-Output "Remember: AOSP-family only on this board. MIUI-family GSIs cannot boot - see docs/14."
