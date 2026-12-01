#!/system/bin/sh
# vegas26 NFC HAL trigger.
#
# /vendor/etc/init/vendor.nxp.hardware.nfc@1.2-service.rc:
#   on property:ro.vendor.hw.nfc=nq && property:persist.vendor.nfc.config_file_name=*
#       start vendor.nfc_hal_service
#
# ro.vendor.hw.nfc is already "nq" on this device. The config-file property is
# never set by a GSI, so the HAL never starts and the "nfc" service is missing.
#
# The value does not need to persist: setting it fires the init trigger, which is
# what starts the HAL. libnfc-nxp_220e_orlando.conf matches this board's
# "orlando" device overlay.
setprop persist.vendor.nfc.config_file_name libnfc-nxp_220e_orlando.conf
