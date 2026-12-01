# 14 — Alternate system images (GSIs) that actually boot

The tested default for `vegas26` is **LineageOS 23.2 microG (Android 16)** — degoogled,
microG, verified end to end. This page covers the alternatives that work, the ones that
cannot, and the post-install steps every one of them needs.

## What works: the AOSP / TrebleDroid family

All of these are **single `system.img` GSIs** flashed to `system` in fastbootd, keeping
the stock `vendor`. They share the AOSP crypto path that this vendor's KeyMint accepts.

| ROM | Base | Status | Notes |
|---|---|---|---|
| **LineageOS 23.2 microG** | Android 16 | verified (default) | degoogled, microG |
| **Infinity-X 4.2** | Android 17 | **verified 2026-11-30** | vanilla, Lineage-based, feature-heavy |
| **Voltage 5.11** | Android 16 | expected to work | clean AOSP, EROFS image |
| **AOSP 16 (ponces)** | Android 16 | expected to work | baseline |
| **SuperiorOS** | Android 15 | expected to work | older base |

"Expected" means same family and same flash path as two verified installs — not yet
booted on this unit. Update the table when you test one.

Infinity-X is built on Lineage, so its `/system` ships Lineage packages
(`org.lineageos.*`, `lineageos.platform`). That is normal, not leftover data.

## What cannot work: the MIUI family

HyperOS 3, ColorOS 16 and Realme UI were all tested and **all fail identically**.

They boot to roughly 22 seconds, start their services (`hypsys_system`, `inject_mgr`,
`init.miui.opconfig`), and then abort themselves:

```text
init: Calling: /system/bin/vdc cryptfs encryptFstab /dev/block/by-name/userdata /data false f2fs false 0
vdc: Command: cryptfs encryptFstab ... Failed: Status(-8, EX_SERVICE_SPECIFIC): '0: '
init: [libfs_mgr] Encryption failed
init: Exec service failed, status 25: Rebooting into recovery, reason: init_user0_failed
```

`encryptFstab` is `vold` — a **system-image** component. MIUI's `vold` cannot set up
metadata encryption against this vendor's KeyMint, so `init_user0` fails, and a failing
`init_user0` is a hard boot abort by design.

Verified as **not** a partitioning or formatting problem:

- tried with a blank `/data` — fails
- tried with f2fs formatted with `encrypt,project_quota,extra_attr,casefold` — fails
- tried with ext4 — fails
- tried with an already-encrypted `/data` inherited from a working Lineage boot — fails

Do not spend an evening on it. AOSP-family GSIs use the vendor-compatible path; MIUI's
does not.

## Flashing an alternate GSI

```powershell
adb reboot fastboot
fastboot devices -l                      # confirm fastbootd, is-userspace: yes

# only if "Not enough space to resize partition":
fastboot delete-logical-partition product_a
fastboot delete-logical-partition product_b

fastboot flash system <gsi>.img
fastboot reboot
```

`.xz` images must be decompressed first; `.zip` packages usually contain a single
`system.img` — check before flashing, because some bundle extra images.

**Sizes matter.** `super` is a fixed 10.69 GiB. A 3 GiB image fits alongside `product`;
a 7 GiB image does not, and needs `product` deleted.

## Post-install: three settings every GSI needs

Run [`scripts/postinstall-gsi.sh`](../scripts/postinstall-gsi.sh) over adb:

```powershell
adb push scripts\postinstall-gsi.sh /data/local/tmp/postinstall.sh
adb shell sh /data/local/tmp/postinstall.sh
```

What it fixes, and why each one matters:

1. **`preferred_network_mode = 9`** — GSIs default to `0` (`WCDMA_PREF`, 3G). US 3G is
   shut down, so the radio finds nothing and reports `OUT_OF_SERVICE` with no serving
   cell. It looks exactly like a broken modem. Confirmed on Lineage 23.2 and
   Infinity-X 4.2, and it resets on every fresh install and after every factory reset.
2. **`statusbar_extra_padding_top = 8`** — without it the expanded-shade clock is clipped
   at the top edge, because the header row starts at `y=0` on a 68 px bar.
3. **cutout emulation off** — `com.android.internal.display.cutout.emulation.hole` "fixes"
   the clipping by reserving 68 px at the top, which the launcher renders as a grey band.
   Leave it disabled and use the padding setting instead.

A fourth, for rooted installs: **Magisk defaults to "Superuser access: Apps only"**, so
`adb shell su` is silently denied. Set *Magisk → Settings → Superuser → Apps and ADB*.

## The encryption rule (read before any wipe)

**Format `/data` from stock recovery, never from a custom recovery or a CLI `mkfs`.**

A CLI `make_f2fs` produces a volume that mounts, then fails at `encryptFstab` on the next
boot (`enablefilecrypto_failed` on Lineage, `init_user0_failed` on MIUI), and the phone
boots to recovery instead of the ROM. The stock recovery factory reset is the vendor's
own `--wipe_data` path and sets metadata encryption up correctly.

From Android, **Settings → System → Reset options → Erase all data** is equally safe and
easier — it is the running system performing its own reset.

To use stock recovery instead:

```powershell
fastboot flash vendor_boot_a revert\vendor_boot_a.img
fastboot reboot recovery
```

Then `Wipe data/factory reset` in the stock recovery menu, and re-flash OrangeFox
afterwards.

## Restoring a saved image set

The bootloader refuses a full `super` unless the vbmeta pair is written **first** — and
fastbootd refuses it outright:

```powershell
# bootloader, in this order
fastboot flash vbmeta         vbmeta_a.img
fastboot flash vbmeta_system  vbmeta_system_a.img
fastboot flash super          super.img

# init_boot cannot be flashed with fastboot on this unit
fastboot reboot recovery
adb shell dd if=/sdcard/init_boot_a.img of=/dev/block/by-name/init_boot_a bs=4M
adb shell sync
```

`fastboot flash super` in fastbootd fails with `Writing 'super' FAILED (remote: 'No such
file or directory')`; the bootloader path works and takes ~4.5 minutes for 11.5 GB.

## microG works on Infinity-X without patching

This one is worth documenting because the obvious assumption is wrong: Infinity-X's
`frameworks_base` already carries LineageOS's key-pinned microG spoofing —
`com.android.internal.content.MicrogUtils`, its JNI implementation, and the
`PackageManager` hooks in `AppsFilterImpl` and `ComputerEngine`.

The framework trusts any package named `com.google.android.gms`,
`com.android.vending` or `app.revanced.android.gms` **if it is signed with microG's
official key**.

**Do not look for `android.permission.FAKE_PACKAGE_SIGNATURE`.** It does not exist on this
ROM, and that is not a sign that spoofing is missing — Lineage's design does not use it.

So no ROM build is required:

```powershell
pwsh -File scripts/install-microg.ps1
```

or by hand:

```powershell
adb install -r com.google.android.gms-<ver>.apk
adb install -r com.android.vending-<ver>.apk
adb install -r --bypass-low-target-sdk-block GsfProxy.apk
```

`GsfProxy` targets SDK 23, and Android 14+ refuses anything below 24 without the
`--bypass-low-target-sdk-block` flag.

Then grant permissions, or the self-check reports warnings:

```powershell
adb shell pm grant com.google.android.gms android.permission.ACCESS_FINE_LOCATION
# ...and COARSE/BACKGROUND location, READ/WRITE_EXTERNAL_STORAGE, READ_CONTACTS, GET_ACCOUNTS
```

Self-check on 2026-12-01 (Infinity-X 4.2, Android 17):

```text
System spoofs signature ......................... yes
microG Services installed / correct signature .... yes
microG Companion installed / correct signature ... yes
microG Services Framework installed .............. yes
location / storage / contacts permissions ........ granted
```

That is the same microG the LineageOS-for-microG GSI ships, installed as user apps on a
newer Android.

## Checking the install

[`scripts/device-health-check.ps1`](../scripts/device-health-check.ps1) runs a read-only
sweep over system, display, features, hardware services, radios, power and storage. On
Infinity-X 4.2 (2026-12-01) it reports **41 pass / 0 warn / 0 fail**.

Feature flags can lie — but here the hardware was real and the HAL was simply never started.
**NFC is the example on this unit**, and it is fixable.

`pm list features` advertises NFC and `com.android.nfc` runs, yet:

```text
$ adb shell service check nfc
Service nfc: not found
```

The vendor *does* ship the HAL — `/vendor/bin/hw/vendor.nxp.hardware.nfc@1.2-service`,
`android.hardware.nfc@1.0/1.1/1.2.so`, `nfc_nci.nqx.default.hw.so`, and the permission
XMLs. The problem is its init script:

```text
# /vendor/etc/init/vendor.nxp.hardware.nfc@1.2-service.rc
on property:ro.vendor.hw.nfc=nq && property:persist.vendor.nfc.config_file_name=*
    start vendor.nfc_hal_service
```

`ro.vendor.hw.nfc=nq` is set. `persist.vendor.nfc.config_file_name` is **empty** on a GSI
(the stock Motorola system used to set it), so the service never starts and Android
reports "service not found".

Fix: set that property at boot. [`magisk/nfc-hal-fix/`](../magisk/nfc-hal-fix/) is a
Magisk module that does it in `post-fs-data.sh`:

```sh
setprop persist.vendor.nfc.config_file_name libnfc-nxp_220e_orlando.conf
```

The value does not need to persist — setting it fires the init trigger, which is what
starts the HAL. Result after installing and rebooting:

```text
service check nfc  -> found
ps                  -> vendor.nxp.hardware.nfc@1.2-service running
dumpsys nfc         -> mState=on
```

Install it with Magisk (`magisk --install-module nfc-hal-fix.zip`, or Magisk → Modules →
Install from storage) and reboot.

Practical rule: `pm list features` is necessary, not sufficient. Confirm the service with
`service check <name>` — and when a service is missing but the binary exists, read its
init `.rc` for the trigger property.

Two checks in the script are functional rather than presence-based, and both were needed:

- **`wifi scan`** issues a real scan and counts visible APs (35 on the test unit).
- **`vibrator drive`** starts a 1.5 s effect and samples `currentState` mid-way — it must
  read `VIBRATING`. Presence alone is not proof, and haptics from `adb shell` are
  suppressed as `ignored_background`, so `cmd vibrator_manager feedback` silently does
  nothing even when the motor is fine.
- **`accel live`** parses a real sample and requires gravity (`|g|` between 4 and 15 m/s²).
  A sensor that enumerates but never streams fails this.

NFC tag reading was verified separately: tapping an ISO-DEP card produced a full
activation (`Mode = A Passive Poll`, APDU exchange, tag ID). Nothing appeared on screen
because no app registers for `android.nfc.action.TAG_DISCOVERED` on a bare GSI — install
NFC Tools to actually use it.

## Keeping it current

Every build on this page will age. Where the latest lives:

| Project | Latest releases | Notes |
|---|---|---|
| Infinity-X | <https://github.com/Doze-off/ProjectInfinity-X_gsi/releases> | pick `arm64-ab`; `VANILLA` for no Google, `GAPPS` otherwise |
| Voltage | <https://github.com/Doze-off/voltage_a16_treble/releases> | EROFS and EXT4 variants; either works |
| AOSP | <https://github.com/ponces/treble_aosp/releases> | baseline, most boring and most reliable |
| LineageOS for microG (default here) | <https://sourceforge.net/projects/lineageos-4-microg/files/GSI/16/> | the degoogled family; take arm64 A/B **ext4**, not `vndklite`; the checker reads this via RSS |
| LineageOS GSI (alt builder) | <https://github.com/MisterZtr/LineageOS_gsi/releases> | separate build line, often older |
| SuperiorOS | <https://github.com/ChonDoit/treble_superior_patches/releases> | often a version behind |
| PixelOS | <https://github.com/mytja/treble_pixelos/releases> | GApps only |

New projects do not get announced anywhere central — they show up in the GSI indexes:

- <https://github.com/ReeMos-GSI/Gsi-List-2026> (continues phhusson's list)
- <https://github.com/TrebleDroid/treble_experimentations/wiki/Generic-System-Image-(GSI)-list>

LineageOS builds circulate from several builders. The default image here comes from the
**lineageos-4-microg** SourceForge project, and that is what the checker reads (via RSS —
the project has no GitHub releases). MisterZtr's GitHub builds are a separate line and are
often older, so do not "update" to them expecting a newer Lineage.

### What you are running

```powershell
adb shell getprop ro.build.display.id        # date-coded build id
adb shell getprop ro.build.version.release   # Android version
adb shell getprop ro.lineage.version         # 23.2-20261118-UNOFFICIAL-GSI
adb shell getprop ro.infinity.build.date     # 27.11.2026
adb shell getprop ro.vendor.build.date       # vendor (stock, should not change)
```

Or run the checker, which compares the phone against every repo above and lists the
current `arm64` assets and their sizes:

```powershell
pwsh -File scripts/check-gsi-updates.ps1
```

### Updating without losing data

Flash the newer `system.img` the same way — a system-only swap keeps `/data`, so apps
survive. Keep the previous image until the new one boots. If a newer build bootloops,
restore with the sequence above rather than formatting: `super` + the Data nandroid is
always faster than rebuilding a phone.

## Sources

- Infinity-X GSIs: <https://github.com/Doze-off/ProjectInfinity-X_gsi/releases>
- Voltage: <https://github.com/Doze-off/voltage_a16_treble/releases>
- AOSP: <https://github.com/ponces/treble_aosp/releases>
- LineageOS GSI: <https://github.com/MisterZtr/LineageOS_gsi/releases>
- HyperOS / ColorOS / Realme ports (do not work here): `mystic-gsi-updates` on SourceForge
- GSI index: <https://github.com/ReeMos-GSI/Gsi-List-2026>
- TrebleDroid: <https://github.com/TrebleDroid/treble_experimentations>
