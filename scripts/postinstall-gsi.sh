#!/system/bin/sh
# vegas26 (Moto G Power 2026, XT2617V) — post-install fixups for AOSP-family GSIs.
#
#   adb push scripts/postinstall-gsi.sh /data/local/tmp/postinstall.sh
#   adb shell sh /data/local/tmp/postinstall.sh
#
# Idempotent: safe to re-run. See docs/14-alternate-gsis.md for why each step exists.

echo "== 1. preferred network type (kills the 3G default) =="
# GSIs default to 0 (WCDMA_PREF). US 3G is shut down, so the radio finds nothing and
# reports OUT_OF_SERVICE with no serving cell. This is the most common false alarm.
settings put global preferred_network_mode 9
settings put global preferred_network_mode1 9

echo "== 2. status bar headroom (stops the shade clock clipping) =="
settings put system statusbar_extra_padding_top 8

echo "== 3. cutout emulation off (it reserves 68px and shows a grey band) =="
cmd overlay disable com.android.internal.display.cutout.emulation.hole 2>/dev/null

echo "== 4. radio kick =="
# Not automated: toggling airplane mode reboots some builds. The preferred-network change
# applies at the next radio restart (reboot, or SIM re-insert).
echo "   if data does not attach, toggle airplane mode once by hand"

echo "== state =="
echo "sim      : $(getprop gsm.sim.state)"
echo "operator : $(getprop gsm.operator.alpha)"
echo "network  : $(getprop gsm.network.type)"
echo "pref mode: $(settings get global preferred_network_mode)"
echo "padding  : $(settings get system statusbar_extra_padding_top)"
echo "done"
