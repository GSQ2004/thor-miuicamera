#!/system/bin/sh
MODDIR=${0%/*}
MODPATH=$MODDIR
# A prior boot may have ended while service.sh held this empty lock directory.
rmdir /data/adb/thor_miuicamera/runtime-lock 2>/dev/null
. "$MODDIR/support.sh"
. "$MODDIR/compatibility.sh"
thor_driver=$(sha256sum /vendor/lib/modules/camera.ko 2>/dev/null); thor_driver=${thor_driver%% *}
thor_hal=$(sha256sum /vendor/lib64/hw/camera.qcom.so 2>/dev/null); thor_hal=${thor_hal%% *}
thor_gui=$(sha256sum /system/lib64/libgui.so 2>/dev/null); thor_gui=${thor_gui%% *}
if ! select_camera_profile "$(thor_actual_api)" "$thor_driver" "$thor_hal" "$thor_gui"; then
  touch "$MODDIR/skip_mount"
  printf '%s\n' "E_ROM_CHANGED: $camera_profile_error" "Disable module, reinstall on the updated ROM; report: $THOR_ISSUE_URL" > "$MODDIR/context-error.log"
  exit 1
fi
thor_installed_api=$(sed -n 's/^api=//p' "$MODDIR/compatibility-profile.prop")
if [ "$thor_installed_api" != "$(thor_actual_api)" ]; then
  touch "$MODDIR/skip_mount"
  printf '%s\n' "E_ROM_CHANGED: selected payload API differs; reinstall module. $THOR_ISSUE_URL" > "$MODDIR/context-error.log"
  exit 1
fi
. "$MODDIR/refresh-caches.sh"
if ! thor_refresh_parser; then
  printf '%s\n' "E_PARSER_CACHE: targeted backup/refresh failed. $THOR_ISSUE_URL" > "$MODDIR/cache-error.log"
fi
# Runs before systemless mounting and zygote. Refresh after same-branch updates.
. "$MODDIR/prepare-contexts.sh"
if ! prepare_camera_contexts "$MODDIR"; then
  touch "$MODDIR/skip_mount"
  printf '%s\n' "E_SEAPP: camera app mapping unavailable. Disable module and submit issue: $THOR_ISSUE_URL" > "$MODDIR/context-error.log"
fi

