#!/system/bin/sh
# Sourced by service.sh after sys.boot_completed. No endless process polling.
thor_boot_check() (
  umask 077
  [ ! -L /data/adb/thor_miuicamera ] || return 1
  mkdir -p /data/adb/thor_miuicamera || return 1
  chmod 0700 /data/adb/thor_miuicamera
  mkdir /data/adb/thor_miuicamera/runtime-lock 2>/dev/null || { echo 'E_BUSY: runtime check already running; retry later.'; return 1; }
  trap 'rmdir /data/adb/thor_miuicamera/runtime-lock' EXIT
  thor_boot_check_locked
)
thor_boot_check_locked() {
  MODPATH=$MODDIR
  . "$MODPATH/support.sh"
  thor_state_dir || return 1
  thor_mount_engine=boot-verification
  thor_profiles_active=false
  thor_transport=$(sed -n 's/^root_transport=//p' "$MODPATH/compatibility-profile.prop")
  if [ "$thor_transport" = ksu ]; then
    thor_detect_ksu_mount || {
      thor_report E_MOUNT_ENGINE '重启后未检测到已启用的挂载元模块。' '检查元模块状态并重启；仍失败请提交 issue。' > "$THOR_STATE/runtime-report.txt"; return 1
    }
    "$MODPATH/bin/ksu-mount-guard" probe > "$MODPATH/ksu-probe.log" 2>&1 || {
      thor_report E_KSU_TRANSPORT '重启后 KernelSU 接口不可用 / KernelSU transport unavailable after reboot.' '检查内核与管理器，提交 issue。' > "$THOR_STATE/runtime-report.txt"; return 1;
    }
    if [ -z "$(thor_uid com.android.camera)" ]; then
      thor_report E_REGISTRATION '相机尚未注册。' '解锁后点击模块操作重试，仍失败请检查启动日志和挂载报告。' > "$THOR_STATE/runtime-report.txt"
      return 1
    fi
    thor_prepare_profiles || {
      thor_rollback_profiles
      thor_report E_APP_MOUNT '重启后相机或桌面挂载设置受限 / App mount policy failed after boot.' '查看下方具体错误；请在管理器关闭相机和桌面的卸载模块并保持 root 关闭，无法配置请提交 issue。' > "$THOR_STATE/runtime-report.txt"; return 1;
    }
  fi
  thor_expected=$(sha256sum "$MODPATH/system/priv-app/MiuiCamera/MiuiCamera.apk"); thor_expected=${thor_expected%% *}
  thor_visible=$(sha256sum /system/priv-app/MiuiCamera/MiuiCamera.apk 2>/dev/null); thor_visible=${thor_visible%% *}
  if [ "$thor_expected" != "$thor_visible" ]; then
    thor_report E_SYSTEM_MOUNT '系统未挂载本模块 APK / Module APK not mounted.' '检查挂载元模块是否工作、是否有其他模块覆盖；请提交 issue。' > "$THOR_STATE/runtime-report.txt"; return 1
  fi
  if [ "$thor_mount_engine" = hybrid_mount ]; then
    thor_bad_path=$(thor_verify_hybrid_files "$MODPATH/system" "") || {
      thor_report E_HYBRID_PATH "Hybrid Mount 下文件缺失或内容不符 $thor_bad_path" '检查 thor_miuicamera_los24 的路径规则和模块冲突，可选 Magic Mount 后重启复测；仍失败请附报告提交 issue。' > "$THOR_STATE/runtime-report.txt"; return 1
    }
  fi
  thor_launcher=$(thor_home)
  [ -n "$thor_launcher" ] || {
    thor_report E_HOME '无法确定当前桌面 / HOME could not be resolved.' '切换到主用户默认桌面后重试，提交 issue。' > "$THOR_STATE/runtime-report.txt"; return 1;
  }
  # Verify already-running app namespaces; a new profile only affects fresh processes.
  for thor_pkg in com.android.camera "$thor_launcher"; do
    for thor_pid in $(pidof "$thor_pkg" 2>/dev/null); do
      thor_process_hash=$(sha256sum "/proc/$thor_pid/root/system/priv-app/MiuiCamera/MiuiCamera.apk" 2>/dev/null)
      thor_process_hash=${thor_process_hash%% *}
      if [ "$thor_process_hash" != "$thor_expected" ]; then
        am force-stop --user 0 "$thor_pkg" >/dev/null 2>&1
        printf 'stale_namespace_restarted=%s\n' "$thor_pkg" >> "$MODPATH/startup.log"
      fi
    done
  done
  if [ -f "$MODPATH/refresh-pending" ]; then
    thor_wait=0
    while [ "$(getprop sys.user.0.ce_available)" != true ] && [ "$thor_wait" -lt 150 ]; do sleep 2; thor_wait=$((thor_wait+1)); done
    if [ "$(getprop sys.user.0.ce_available)" != true ]; then
      thor_report E_UNLOCK '等待解锁超时，缓存刷新待重试 / Unlock timed out; refresh pending.' '解锁后点击模块操作重试；无须清空桌面数据。' > "$THOR_STATE/runtime-report.txt"; return 1
    fi
    thor_icon_dir=$(mktemp -d "$THOR_STATE/icons.XXXXXX") || return 1
    chmod 0700 "$thor_icon_dir"
    # Primary-user serial is 0 on the supported owner-user installation.
    if thor_java icons 0 "$thor_launcher" 0 "$thor_icon_dir" > "$thor_icon_dir/refresh.log" 2>&1; then
      if grep -Eq '^icon_rows_refreshed=[1-9]' "$thor_icon_dir/refresh.log"; then
        am force-stop --user 0 "$thor_launcher" >/dev/null 2>&1
      fi
      # No matching database means this launcher does not expose the supported cache schema.
      if grep -q '^icon_cache=not-present' "$thor_icon_dir/refresh.log"; then
        thor_report W_ICON_CACHE '桌面未使用已识别的图标缓存 / Launcher cache format not detected.' '相机挂载已通过；如仍显示旧图标，请提交桌面名称和版本的 issue，勿清空桌面数据。' > "$THOR_STATE/runtime-report.txt"
      else
        thor_report READY '挂载检查和相机图标定向刷新完成 / Mount checks and targeted refresh passed.' '请实测拍照、录像、防抖和高倍取景；通过后再发布。' > "$THOR_STATE/runtime-report.txt"
      fi
      rm -f "$MODPATH/refresh-pending"
    else
      thor_report E_ICON_CACHE '图标缓存结构不支持或定向刷新失败 / Targeted icon refresh failed.' '保留桌面数据，请提交 runtime-report.txt 与图标缓存错误代码；模块操作可重试。' > "$THOR_STATE/runtime-report.txt"
      cat "$thor_icon_dir/refresh.log" >> "$THOR_STATE/runtime-report.txt"
      return 1
    fi
  else
    thor_report READY '重启后挂载策略检查通过 / Post-boot mount checks passed.' '如果切换图标模式后异常，请点击模块操作收集报告并提交 issue。' > "$THOR_STATE/runtime-report.txt"
  fi
  chmod 0600 "$THOR_STATE"/*report.txt
  thor_profiles_active=false
}
