# 15 — Root on Android 16/17 GSIs (Magisk, no app UI needed)

Root on this unit means **Magisk in `init_boot_a`**. `fastboot flash init_boot_a` is
rejected with `Preflash validation failed`, so the patched image has to be written with
`dd` from a rooted environment — recovery works.

This procedure was verified on **Infinity-X 4.2 (Android 17)** on 2026-11-30 and
reproduces the earlier Magisk 31.1 install on Lineage 23.2.

## Why patch the stock image

`init_boot_a` in `private-backups-2026-11-21` is the **stock** image. Always patch a stock
image; patching an already-patched one produces a broken second layer. If your working
install is already rooted, dump the stock image from the firmware zip or reuse the backup
— do not re-patch the live partition.

## 1. Prepare the patch environment on the phone

The Magisk APK carries everything `boot_patch.sh` needs; the manager UI is optional.

```powershell
# extract from Magisk-v31.1.apk (7-Zip / PeaZip)
#   assets\boot_patch.sh
#   assets\util_functions.sh
#   lib\arm64-v8a\libmagiskboot.so  -> magiskboot
#   lib\arm64-v8a\libmagiskinit.so  -> magiskinit
#   lib\arm64-v8a\libmagisk.so      -> magisk
#   lib\arm64-v8a\libinit-ld.so     -> init-ld

adb shell "rm -rf /data/local/tmp/magisk; mkdir -p /data/local/tmp/magisk"
adb push boot_patch.sh util_functions.sh magiskboot magiskinit magisk init-ld /data/local/tmp/magisk/
adb push init_boot_a.img /data/local/tmp/magisk/init_boot.img
adb shell "chmod 755 /data/local/tmp/magisk/*"
```

## 2. Patch

```powershell
adb shell "cd /data/local/tmp/magisk && KEEPVERITY=false KEEPFORCEENCRYPT=true sh boot_patch.sh init_boot.img"
```

Expected tail:

```text
Parsing boot image: [init_boot.img]
HEADER_VER      [4]
KERNEL_SZ       [0]
RAMDISK_SZ      [2631657]
RAMDISK_FMT     [lz4_legacy]
...
Repack to boot image: [new-boot.img]
```

`new-boot.img` is the same size as the input (8 MiB here).

## 3. Write it

```powershell
adb pull /data/local/tmp/magisk/new-boot.img .
adb reboot bootloader
# bootloader menu -> Recovery mode -> Power  (OrangeFox)

adb push new-boot.img /sdcard/magisk-init_boot.img
adb shell "sync; dd if=/sdcard/magisk-init_boot.img of=/dev/block/by-name/init_boot_a bs=4M; sync"
```

Verify the write, don't assume it:

```powershell
adb shell "sha256sum /sdcard/magisk-init_boot.img /dev/block/by-name/init_boot_a"
# both hashes must match each other and the local file
```

## 4. Install the manager and enable ADB root

```powershell
adb install -r Magisk-v31.1.apk
```

Open Magisk once. It reports `Installed 31.1` and `Ramdisk: Yes` when the patch is live.
If it offers **"Requires additional setup"**, accept it and let it reboot.

Then set **Settings → Superuser → Superuser access → Apps and ADB**. Without that,
`adb shell su` returns `Permission denied` with no prompt — Magisk's default is
`Apps only`, which is not a broken root, just a policy.

## Verifying

```powershell
adb shell su -c id
# uid=0(root) gid=0(root) context=u:r:magisk:s0
```

`u:r:magisk:s0` is the real Magisk domain. `magiskd` running is the other signal:

```powershell
adb shell "ps -A | grep magisk"     # root   1415   1   ... S magiskd
```

The `su` binary may only exist at `/debug_ramdisk/su` on some GSIs — `su` on `PATH` is
provided by Magisk's overlay and does not always appear on AOSP GSIs.

## Notes

- **Zygisk** is off after a fresh patch. Enable it in Magisk → Settings → Zygisk if a
  module needs it (LSPosed and most modern modules do), then reboot.
- Modules install from **Magisk → Modules → Install from storage**.
- The patched `init_boot` is part of the restore point. Re-dumping it after rooting is
  what makes the snapshot restore exactly.
- If a ROM update replaces `init_boot`, root is gone and this procedure repeats.
