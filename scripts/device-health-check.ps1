# device-health-check.ps1
# Post-install regression check for vegas26 (Moto G Power 2026) running any GSI.
#
#   pwsh -File scripts/device-health-check.ps1
#   pwsh -File scripts/device-health-check.ps1 -Save
#
# Read-only. Every check is independent; one failure does not stop the rest.
# PASS = expected / WARN = worth a look / INFO = informational / ABSENT = not advertised.

param([switch]$Save)

function Sh([string]$cmd) {
    try { return (((adb shell $cmd 2>$null) -join "`n")).Trim() } catch { return '' }
}
function Prop([string]$p) { return (Sh "getprop $p") }
function Cut([string]$s, [int]$n = 90) {
    if ($null -eq $s) { return '' }
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -le $n) { return $s }
    return $s.Substring(0, $n) + '...'
}

$rows = New-Object System.Collections.Generic.List[object]
function Add([string]$g, [string]$n, [string]$st, [string]$v) {
    $rows.Add([pscustomobject]@{ Group = $g; Check = $n; Status = $st; Value = (Cut $v) })
}

if (-not (((adb devices 2>$null) -join "`n") -match '\tdevice')) {
    Write-Output 'No adb device. Connect the phone and enable USB debugging.'
    exit 1
}

# ---------------- system ----------------
$boot = Prop 'sys.boot_completed'
Add 'system' 'boot completed' ($(if ($boot -eq '1') { 'PASS' } else { 'FAIL' })) $boot
Add 'system' 'android'        'INFO' (Prop 'ro.build.version.release')
Add 'system' 'build id'       'INFO' (Prop 'ro.build.display.id')
Add 'system' 'security patch' 'INFO' (Prop 'ro.build.version.security_patch')

$abi = Prop 'ro.product.cpu.abi'
Add 'system' 'abi' ($(if ($abi -match 'arm64') { 'PASS' } else { 'WARN' })) $abi

$treble = Prop 'ro.treble.enabled'
Add 'system' 'treble' ($(if ($treble -eq 'true') { 'PASS' } else { 'FAIL' })) $treble
Add 'system' 'vndk'   'INFO' (Prop 'ro.vndk.version')

$crypto = Prop 'ro.crypto.state'
Add 'system' 'crypto' ($(if ($crypto -eq 'encrypted') { 'PASS' } else { 'WARN' })) ((Prop 'ro.crypto.state') + ' / ' + (Prop 'ro.crypto.type'))

$sel = Sh 'getenforce'
Add 'system' 'selinux' ($(if ($sel -eq 'Enforcing') { 'PASS' } else { 'WARN' })) $sel

Add 'system' 'kernel' 'INFO' (Sh 'uname -r')

$magisk = Sh 'su -c magisk -V'
Add 'system' 'root' ($(if ($magisk) { 'PASS' } else { 'WARN' })) $(if ($magisk) { "Magisk $magisk" } else { 'no su' })

# ---------------- display ----------------
Add 'display' 'resolution' 'INFO' ((Sh 'wm size') -replace '.*: ', '')
Add 'display' 'density'    'INFO' ((Sh 'wm density') -replace '.*: ', '')

$disp = Sh 'dumpsys display'
$rates = [regex]::Match($disp, 'supportedRefreshRates \[([^\]]+)\]').Groups[1].Value
if ($rates) { Add 'display' 'refresh rates' 'INFO' $rates }

if ((Sh 'dumpsys input') -match 'touch') {
    Add 'display' 'touch' 'PASS' 'input device present'
} else {
    Add 'display' 'touch' 'FAIL' 'none reported'
}

# ---------------- features ----------------
$feat = (Sh 'pm list features').ToLower()
$wanted = [ordered]@{
    'camera'         = 'android.hardware.camera'
    'camera flash'   = 'android.hardware.camera.flash'
    'camera front'   = 'android.hardware.camera.front'
    'wifi'           = 'android.hardware.wifi'
    'wifi direct'    = 'android.hardware.wifi.direct'
    'bluetooth'      = 'android.hardware.bluetooth'
    'bluetooth le'   = 'android.hardware.bluetooth_le'
    'nfc'            = 'android.hardware.nfc'
    'telephony'      = 'android.hardware.telephony'
    'telephony data' = 'android.hardware.telephony.data'
    'gps'            = 'android.hardware.location.gps'
    'fingerprint'    = 'android.hardware.fingerprint'
    'accelerometer'  = 'android.hardware.sensor.accelerometer'
    'gyroscope'      = 'android.hardware.sensor.gyroscope'
    'proximity'      = 'android.hardware.sensor.proximity'
    'light'          = 'android.hardware.sensor.light'
    'compass'        = 'android.hardware.sensor.compass'
    'barometer'      = 'android.hardware.sensor.barometer'
    'audio output'   = 'android.hardware.audio.output'
    'microphone'     = 'android.hardware.microphone'
    'usb host'       = 'android.hardware.usb.host'
    'vulkan'         = 'android.hardware.vulkan.version'
}
foreach ($k in $wanted.Keys) {
    if ($feat -match [regex]::Escape($wanted[$k])) { Add 'features' $k 'PASS' 'present' }
    else { Add 'features' $k 'ABSENT' 'not advertised' }
}

# ---------------- hardware services ----------------
$camCount = [regex]::Match((Sh 'dumpsys media.camera'), 'Number of camera devices:\s*(\d+)').Groups[1].Value
Add 'hardware' 'cameras' ($(if ($camCount -and [int]$camCount -gt 0) { 'PASS' } else { 'FAIL' })) $camCount

$sens = [regex]::Match((Sh 'dumpsys sensorservice'), 'Total (\d+) h/w sensors').Groups[1].Value
Add 'hardware' 'sensors' ($(if ($sens -and [int]$sens -gt 0) { 'PASS' } else { 'FAIL' })) "$sens h/w sensors"

# functional: the accelerometer should be streaming plausible values (gravity ~9.8 m/s2).
$accDump = Sh 'dumpsys sensorservice'
$accIdx = $accDump.IndexOf('lsm6dso_acc: last')
$acc = $null
if ($accIdx -ge 0) {
    $seg = $accDump.Substring($accIdx, [Math]::Min(400, $accDump.Length - $accIdx))
    $acc = [regex]::Match($seg, 'wall=[\d:.]*\)\s*(-?\d+\.\d+),\s*(-?\d+\.\d+),\s*(-?\d+\.\d+)')
}
if ($acc -and $acc.Success) {
    $mag = [math]::Sqrt([math]::Pow([double]$acc.Groups[1].Value,2) + [math]::Pow([double]$acc.Groups[2].Value,2) + [math]::Pow([double]$acc.Groups[3].Value,2))
    Add 'hardware' 'accel live' ($(if ($mag -gt 4 -and $mag -lt 15) { 'PASS' } else { 'WARN' })) ("|g|={0:N1} m/s2" -f $mag)
} else {
    Add 'hardware' 'accel live' 'WARN' 'no samples reported'
}

$vib = Sh 'dumpsys vibrator_manager'
Add 'hardware' 'vibrator' ($(if ($vib -match 'Default HAL Vibrator') { 'PASS' } else { 'WARN' })) $(if ($vib -match 'Default HAL Vibrator') { 'present' } else { 'not reported' })

# functional: presence is not proof - sample the state mid-vibration. Haptics from
# `adb shell` are suppressed as ignored_background, so it must be a direct effect.
try {
    Start-Process -FilePath 'adb' -ArgumentList 'shell','cmd vibrator_manager synced oneshot 1500' -WindowStyle Hidden -ErrorAction Stop | Out-Null
    Start-Sleep -Milliseconds 600
    $vstate = [regex]::Match((Sh 'dumpsys vibrator_manager'), 'currentState = (\w+)').Groups[1].Value
    Add 'hardware' 'vibrator drive' ($(if ($vstate -eq 'VIBRATING') { 'PASS' } else { 'WARN' })) "state=$vstate"
} catch {
    Add 'hardware' 'vibrator drive' 'INFO' 'could not sample'
}

$fpSvc = Sh 'service check fingerprint'
Add 'hardware' 'fingerprint' ($(if ($fpSvc -match 'found') { 'PASS' } else { 'FAIL' })) 'service + provider'

$svcList = Sh 'service list'
Add 'hardware' 'widevine' ($(if ($svcList -match 'IDrmFactory/widevine') { 'PASS' } else { 'WARN' })) 'DRM factory present'
Add 'hardware' 'face hal' ($(if ($svcList -match 'biometrics\.face') { 'PASS' } else { 'INFO' })) 'IFace present'

# ---------------- radios ----------------
$sim = Prop 'gsm.sim.state'
if ($sim -match 'ABSENT') {
    Add 'radio' 'sim' 'INFO' 'absent (no card inserted)'
} else {
    Add 'radio' 'sim' ($(if ($sim -match 'LOADED') { 'PASS' } else { 'WARN' })) $sim
    Add 'radio' 'operator' 'INFO' (Prop 'gsm.operator.alpha')
    $net = Prop 'gsm.network.type'
    Add 'radio' 'network' ($(if ($net -match 'LTE|NR') { 'PASS' } else { 'WARN' })) $net
}

$btState = [regex]::Match((Sh 'dumpsys bluetooth_manager'), 'State:\s*(\w+)').Groups[1].Value
Add 'radio' 'bluetooth' 'INFO' $(if ($btState) { "state=$btState" } else { 'no answer' })

$nfcSvc = Sh 'service check nfc'
if ($nfcSvc -match 'not found') {
    Add 'radio' 'nfc' 'WARN' 'advertised in features, but no HAL service'
} else {
    Add 'radio' 'nfc' 'PASS' (Cut $nfcSvc 40)
}

# functional: can the radio actually see anything?
Sh 'cmd wifi start-scan' | Out-Null
Start-Sleep -Seconds 6
$apCount = @(((Sh 'cmd wifi list-scan-results') -split "`n" | Select-Object -Skip 1 | Where-Object { $_.Trim() })).Count
Add 'radio' 'wifi scan' ($(if ($apCount -gt 0) { 'PASS' } else { 'WARN' })) "$apCount APs visible"

# ---------------- power ----------------
$bat = Sh 'dumpsys battery'
$lvl = [regex]::Match($bat, 'level:\s*(\d+)').Groups[1].Value
$tmp = [regex]::Match($bat, 'temperature:\s*(\d+)').Groups[1].Value
$hlt = [regex]::Match($bat, 'health:\s*(\d+)').Groups[1].Value
Add 'power' 'battery' 'INFO' "$lvl%"
if ($tmp) {
    $t = [int]$tmp / 10
    Add 'power' 'temperature' ($(if ($t -lt 45) { 'PASS' } else { 'WARN' })) ("{0:N1} C" -f $t)
}
Add 'power' 'health' ($(if ($hlt -eq '2') { 'PASS' } else { 'INFO' })) "code $hlt (2 = good)"

# ---------------- storage ----------------
$dfLine = (Sh 'df -h /data') -split "`n" | Where-Object { $_ -match '/data|dm-' } | Select-Object -Last 1
if ($dfLine) { Add 'storage' '/data' 'INFO' $dfLine }

# ---------------- output ----------------
$last = ''
foreach ($r in $rows) {
    if ($r.Group -ne $last) { Write-Output ''; Write-Output ("== " + $r.Group + " =="); $last = $r.Group }
    Write-Output ("  {0,-18} {1,-7} {2}" -f $r.Check, $r.Status, $r.Value)
}

$pass = @($rows | Where-Object Status -eq 'PASS').Count
$warn = @($rows | Where-Object Status -eq 'WARN').Count
$fail = @($rows | Where-Object Status -eq 'FAIL').Count
Write-Output ''
Write-Output ("summary: {0} pass, {1} warn, {2} fail" -f $pass, $warn, $fail)

if ($Save) {
    $out = 'device-health-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt'
    $rows | Format-Table -AutoSize | Out-String -Width 160 | Set-Content $out
    Write-Output ('report: ' + $out)
}
