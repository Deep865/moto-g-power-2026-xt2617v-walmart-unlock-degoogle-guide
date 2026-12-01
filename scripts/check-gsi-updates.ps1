# check-gsi-updates.ps1
# Compare what is installed on the phone against upstream releases.
#
#   pwsh -File scripts/check-gsi-updates.ps1
#
# Sources:
#   - GitHub releases via `gh` (authenticated, no anonymous quota burn)
#   - SourceForge RSS for the LineageOS-for-microG GSIs (that project has no GitHub)
#
# Read-only: downloads nothing, changes nothing.

function Get-Installed {
    $ok = ((adb devices 2>$null) -join "`n") -match '\tdevice'
    if (-not $ok) { return $null }
    return [pscustomobject]@{
        model   = ((adb shell getprop ro.product.model) -join '').Trim()
        android = ((adb shell getprop ro.build.version.release) -join '').Trim()
        build   = ((adb shell getprop ro.build.display.id) -join '').Trim()
        lineage = ((adb shell getprop ro.lineage.version) -join '').Trim()
        infVer  = ((adb shell getprop ro.infinity.android.version) -join '').Trim()
        infDate = ((adb shell getprop ro.infinity.build.date) -join '').Trim()
    }
}

$installed = Get-Installed

Write-Output "== installed =="
if ($installed) {
    Write-Output ("  model      : " + $installed.model)
    Write-Output ("  android    : " + $installed.android)
    Write-Output ("  build      : " + $installed.build)
    if ($installed.lineage) { Write-Output ("  lineage    : " + $installed.lineage) }
    if ($installed.infDate) { Write-Output ("  infinity   : " + $installed.infVer + "  " + $installed.infDate) }
} else {
    Write-Output "  (no adb device - upstream only)"
}

Write-Output ""
Write-Output "== GitHub releases =="
$repos = [ordered]@{
    'Infinity-X'    = 'Doze-off/ProjectInfinity-X_gsi'
    'Voltage'       = 'Doze-off/voltage_a16_treble'
    'AOSP'          = 'ponces/treble_aosp'
    'SuperiorOS'    = 'ChonDoit/treble_superior_patches'
    'PixelOS'       = 'mytja/treble_pixelos'
    'LineageOS (MisterZtr, alt)' = 'MisterZtr/LineageOS_gsi'
}
$infTag = $null
foreach ($name in $repos.Keys) {
    $repo = $repos[$name]
    try {
        $rel = gh api "repos/$repo/releases/latest" 2>$null | ConvertFrom-Json
        if (-not $rel) { throw 'no release' }
        if ($name -eq 'Infinity-X') { $infTag = $rel.tag_name }
        Write-Output ("{0,-26} {1,-24} {2}" -f $name, $rel.tag_name, $rel.published_at)
        $rel.assets | Where-Object { $_.name -match 'arm64' } | Select-Object -First 4 | ForEach-Object {
            Write-Output ("  " + $_.name + "   " + [math]::Round($_.size / 1MB) + " MB")
        }
    } catch {
        Write-Output ("{0,-26} could not query: {1}" -f $name, $_.Exception.Message)
    }
}

Write-Output ""
Write-Output "== SourceForge (the microG LineageOS GSIs) =="
try {
    $url = 'https://sourceforge.net/projects/lineageos-4-microg/rss?path=/GSI/16'
    $x = [xml](Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 40).Content
    $imgs = $x.rss.channel.item | Where-Object { $_.title.InnerText -match '\.img\.xz$' }
    $imgs | Select-Object -First 4 | ForEach-Object { Write-Output ('  ' + ($_.title.InnerText -replace '.*/','')) }

    $latestName = ($imgs | Select-Object -First 1).title.InnerText
    if ($installed -and $installed.lineage -and $latestName) {
        $instDate = [regex]::Match($installed.lineage, '(\d{8})').Groups[1].Value
        $upDate   = ([regex]::Match($latestName, '(\d{4})\.(\d{2})\.(\d{2})')).Groups[0].Value -replace '\.',''
        if ($instDate -and $upDate) {
            if ($instDate -eq $upDate) { Write-Output "  VERDICT: up to date ($instDate)" }
            elseif ($instDate -gt $upDate) { Write-Output "  VERDICT: installed ($instDate) is NEWER than this feed ($upDate)" }
            else { Write-Output "  VERDICT: OUTDATED - installed $instDate, upstream $upDate" }
        }
    }
} catch {
    Write-Output ("  could not query: " + $_.Exception.Message)
}

Write-Output ""
if ($installed -and $installed.infDate -and $infTag) {
    $i = [regex]::Match($installed.infDate, '(\d{2})\.(\d{2})\.(\d{4})')
    if ($i.Success) {
        $inst = "$($i.Groups[3].Value)-$($i.Groups[2].Value)-$($i.Groups[1].Value)"
        if ($inst -eq $infTag) {
            Write-Output "Infinity-X: up to date ($inst)"
        } elseif ($inst -gt $infTag) {
            Write-Output "Infinity-X: installed $inst is NEWER than the latest release ($infTag)"
        } else {
            Write-Output "Infinity-X: OUTDATED - installed $inst, latest $infTag"
        }
    }
}

Write-Output ""
Write-Output "Remember: AOSP-family only on this board. MIUI-family GSIs cannot boot - see docs/14."
