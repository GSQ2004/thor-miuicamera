#!/system/bin/sh
# Shared, deliberately small support report. No serial, accounts, app list or logcat.
THOR_ISSUE_URL=https://github.com/GSQ2004/thor-miuicamera/issues/new?template=compatibility.yml
THOR_STATE=/data/adb/thor_miuicamera
thor_actual_api() {
  thor_api_source=property
  for thor_build in /system/build.prop /system/system/build.prop; do
    if [ -r "$thor_build" ]; then
      thor_api=$(sed -n 's/^ro.build.version.sdk=//p' "$thor_build" | head -n 1 | tr -d '\r')
      if [ -n "$thor_api" ]; then thor_api_source=$thor_build; printf '%s\n' "$thor_api"; return; fi
    fi
  done
  getprop ro.build.version.sdk
}
thor_state_dir() {
  [ ! -L "$THOR_STATE" ] || return 1
  mkdir -p "$THOR_STATE" || return 1
  chmod 0700 "$THOR_STATE" || return 1
}
thor_detect_ksu_mount() {
  thor_meta=/data/adb/metamodule
  [ -r "$thor_meta/metamount.sh" ] && [ ! -e "$thor_meta/disable" ] &&
    [ ! -e "$thor_meta/remove" ] && grep -qx 'metamodule=1' "$thor_meta/module.prop" || return 1
  if grep -qx 'id=hybrid_mount' "$thor_meta/module.prop"; then
    thor_mount_engine=hybrid_mount
  else
    thor_mount_engine=metamodule-contract
  fi
}
# Hybrid Mount can route each file independently.
thor_verify_hybrid_files() (
  cd "$1" || return 1
  for path in lib64/*.so etc/public.libraries-xiaomi.txt etc/permissions/*.xml etc/sysconfig/*.xml \
              etc/selinux/plat_seapp_contexts product/etc/device_features/thor.xml \
              product/overlay/MiuiCameraOverlayLeicaed/*.apk vendor/lib64/hw/camera.qcom.so \
              vendor/lib64/libmis_plugin_vidhance.so; do
    case "$path" in product/*|vendor/*) target="/$path" ;; *) target="/system/$path" ;; esac
    if [ ! -s "$path" ] || ! cmp -s "$path" "$2$target"; then
      printf '%s\n' "$target"
      return 1
    fi
  done
)
thor_report() {
  printf 'module_version=%s\n' "$(sed -n 's/^version=//p' "$MODPATH/module.prop" 2>/dev/null)"
  printf 'result=%s\nreason=%s\nsuggestion=%s\n' "$1" "$2" "$3"
  printf 'device=%s\narch=%s\napi_actual=%s\napi_property=%s\napi_installer=%s\n' \
    "$(getprop ro.product.device)" "${ARCH:-$(getprop ro.product.cpu.abi)}" \
    "$(thor_actual_api)" "$(getprop ro.build.version.sdk)" "${API:-unknown}"
  printf 'camera_driver_sha256=%s\ncamera_hal_sha256=%s\nlibgui_sha256=%s\n' \
    "${camera_driver_hash:-not-checked}" "${camera_hal_hash:-not-checked}" "${camera_gui_hash:-not-checked}"
  printf 'profile=%s\nmount_engine=%s\nissue=%s\n' "${camera_profile:-not-selected}" "${thor_mount_engine:-not-checked}" "$THOR_ISSUE_URL"
  if [ -s "$MODPATH/ksu-probe.log" ]; then cat "$MODPATH/ksu-probe.log"; fi
  if [ -n "$thor_transaction" ] && [ -d "$thor_transaction" ]; then
    for thor_log in "$thor_transaction"/*.log; do [ ! -f "$thor_log" ] || cat "$thor_log"; done
  fi
}
thor_fail() {
  thor_code=$1 thor_reason=$2 thor_suggestion=$3
  # Called only after the module payload and helpers have been verified.
  if [ "$thor_profiles_active" = true ]; then thor_rollback_profiles || ui_print '! E_ROLLBACK: profile restore needs review.'; fi
  ui_print "! [$thor_code] $thor_reason"
  ui_print "! $thor_suggestion"
  ui_print '! 请保存完整安装输出，并提交兼容性 issue / Please submit a compatibility issue:'
  ui_print "! $THOR_ISSUE_URL"
  if [ "$(id -u)" = 0 ] && thor_state_dir; then
    thor_report "$thor_code" "$thor_reason" "$thor_suggestion" > "$THOR_STATE/install-report.txt"
    chmod 0600 "$THOR_STATE/install-report.txt"
    ui_print "! 精简报告 / Report: $THOR_STATE/install-report.txt"
  fi
  abort "Installation stopped: $thor_code"
}
thor_uid() {
  # Android's authoritative package mapping; never cache an old app UID.
  awk -v package="$1" '$1 == package {print $2; exit}' /data/system/packages.list
}
thor_home() {
  cmd package resolve-activity --brief --user 0 -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null | \
    sed -n '/^[A-Za-z0-9_.]*\//s,/.*,,p' | tail -n 1
}
thor_java() {
  CLASSPATH="$MODPATH/lib/compat-helper.jar" app_process /system/bin ThorCompatibility "$@"
}
thor_cli_support() {
  [ -x /data/adb/ksud ] || return 1
  thor_help=$(/data/adb/ksud profile --help 2>/dev/null)
  printf '%s\n' "$thor_help" | grep -Eq '^[[:space:]]+get[[:space:]]' && \
    printf '%s\n' "$thor_help" | grep -Eq '^[[:space:]]+set[[:space:]]'
}
thor_ensure_app() {
  thor_pkg=$1 thor_app_uid=$2
  case "$thor_app_uid" in ''|*[!0-9]*) return 1 ;; esac
  if [ "$(awk -v uid="$thor_app_uid" '$2 == uid {count++} END {print count+0}' /data/system/packages.list)" != 1 ]; then
    printf '%s\n' 'E_SHARED_UID: target shares a UID; a mount change would affect other apps.' > "$thor_transaction/$thor_pkg.log"
    return 1
  fi
  "$MODPATH/bin/ksu-mount-guard" ensure "$thor_pkg" "$thor_app_uid" "$thor_transaction" > "$thor_transaction/$thor_pkg.log" 2>&1 && return 0
  grep -Eq '^E_APP_ROOT:|^E_UID:' "$thor_transaction/$thor_pkg.log" && return 1
  # A public CLI is preferred to inventing undocumented fork-specific storage edits.
  if thor_cli_support; then
    thor_java profile /data/adb/ksud "$thor_pkg" "$thor_app_uid" "$thor_transaction" >> "$thor_transaction/$thor_pkg.log" 2>&1 && \
      "$MODPATH/bin/ksu-mount-guard" check "$thor_pkg" "$thor_app_uid" >> "$thor_transaction/$thor_pkg.log" 2>&1 && return 0
  fi
  return 1
}
thor_rollback_profiles() {
  thor_rollback_ok=true
  for thor_pkg in com.android.camera "$thor_launcher"; do
    [ -n "$thor_pkg" ] || continue
    thor_app_uid=$(thor_uid "$thor_pkg")
    for thor_backup in "$thor_transaction/$thor_pkg-$thor_app_uid.profile" "$thor_transaction/$thor_pkg-$thor_app_uid.json"; do
      [ -f "$thor_backup" ] || continue
      case "$thor_backup" in
        *.profile) "$MODPATH/bin/ksu-mount-guard" restore "$thor_pkg" "$thor_app_uid" "$thor_backup" ;;
        *.json) thor_java restore /data/adb/ksud "$thor_pkg" "$thor_app_uid" "$thor_transaction" ;;
      esac || thor_rollback_ok=false
    done
  done
  [ "$thor_rollback_ok" = true ]
}
thor_prepare_profiles() {
  thor_launcher=$(thor_home)
  [ -n "$thor_launcher" ] || return 2
  thor_transaction=$(mktemp -d "$THOR_STATE/profiles.XXXXXX") || return 3
  chmod 0700 "$thor_transaction"
  thor_profiles_active=true
  # A first install may not yet have registered the camera package. Boot service retries it.
  thor_camera_uid=$(thor_uid com.android.camera)
  if [ -n "$thor_camera_uid" ]; then
    thor_ensure_app com.android.camera "$thor_camera_uid" || return 4
  else
    [ "$1" = install ] || return 6
    if ! "$MODPATH/bin/ksu-mount-guard" default > "$thor_transaction/new-camera.log" 2>&1; then
      grep -qx 'default_umount_modules=1' "$thor_transaction/new-camera.log" || return 6
      ui_print '- 相机将在重启后注册。解锁后请在管理器中关闭相机的“卸载模块”，保持 Root 授权关闭，再点击模块操作复查。'
    fi
  fi
  thor_ensure_app "$thor_launcher" "$(thor_uid "$thor_launcher")" || return 5
}
