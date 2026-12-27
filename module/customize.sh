#!/system/bin/sh
# Capability checks, not a manager-name allowlist.
. "$MODPATH/support.sh"
[ "$BOOTMODE" = true ] || thor_fail E_BOOTMODE '需要 Android 开机安装 / Android boot-mode required.' '请从 root 管理器安装完整 Release ZIP。'
[ "$(id -u)" = 0 ] || thor_fail E_ROOT '安装进程没有 root / Installer is not root.' '检查管理器与内核是否匹配。'
[ "$ARCH" = arm64 ] || thor_fail E_ARCH '仅支持 arm64 / Unsupported architecture.' '此包只包含 thor 的 64 位依赖。'
[ "$(getprop ro.product.device)" = thor ] || thor_fail E_DEVICE '设备不是 thor / Device is not thor.' '仅适配小米 12S Ultra；其他设备请勿强刷。'
thor_system_api=$(thor_actual_api)
case "$thor_system_api" in 36|37) ;; *) thor_fail E_ANDROID '系统文件中的 Android 版本不受支持 / Unsupported API.' '仅核对 Android 16/17，请提交 ROM 完整版本。' ;; esac
ui_print "- Actual API: $thor_system_api; property API: $(getprop ro.build.version.sdk)"
[ -s "$MODPATH/system/priv-app/MiuiCamera/MiuiCamera.apk" ] || thor_fail E_PAYLOAD '缺少相机 APK / Missing APK.' '请下载完整模块，不要安装 Source code ZIP。'
[ -s "$MODPATH/SHA256SUMS" ] || thor_fail E_CHECKSUMS '缺少校验清单 / Missing checksums.' '请重新下载完整 Release ZIP。'
if ! (cd "$MODPATH" && sha256sum -c SHA256SUMS > payload-check.log 2>&1); then
  cat "$MODPATH/payload-check.log"
  thor_fail E_PAYLOAD_HASH '模块损坏或不完整 / Payload checksum mismatch.' '请重新下载，不要跳过校验。'
fi
camera_driver_hash=$(sha256sum /vendor/lib/modules/camera.ko 2>/dev/null); camera_driver_hash=${camera_driver_hash%% *}
camera_hal_hash=$(sha256sum /vendor/lib64/hw/camera.qcom.so 2>/dev/null); camera_hal_hash=${camera_hal_hash%% *}
camera_gui_hash=$(sha256sum /system/lib64/libgui.so 2>/dev/null); camera_gui_hash=${camera_gui_hash%% *}
. "$MODPATH/compatibility.sh"
select_camera_profile "$thor_system_api" "$camera_driver_hash" "$camera_hal_hash" "$camera_gui_hash" || \
  thor_fail E_CAMERA_PROFILE "$camera_profile_error" '驱动、HAL 或系统库不匹配；请提交 ROM 完整版本与精简报告申请适配，不要强刷。'
ui_print "- Selected camera profile: $camera_profile"
existing_camera=$(pm path com.android.camera 2>/dev/null)
case "$existing_camera" in ''|package:/system/priv-app/MiuiCamera/MiuiCamera.apk) ;; *)
  thor_fail E_PACKAGE_CONFLICT 'com.android.camera 已被占用 / Package conflict.' '请先确认冲突来源；安装器不会自动卸载应用。' ;; esac
thor_state_dir || thor_fail E_STATE '无法创建私有备份目录 / Cannot create private state.' '检查 /data 可写空间与权限。'
[ "$(cmd activity get-current-user 2>/dev/null)" = 0 ] || thor_fail E_USER '非主用户环境暂未验证 / Secondary-user setup unverified.' '请切回主用户安装；需要多用户支持请提交 issue。'
chmod 0755 "$MODPATH/bin/ksu-mount-guard"
if "$MODPATH/bin/ksu-mount-guard" probe > "$MODPATH/ksu-probe.log" 2>&1; then
  thor_root_transport=ksu
  thor_detect_ksu_mount || thor_fail E_MOUNT_ENGINE '未检测到启用的 system 挂载接口。' '启用 Hybrid Mount 或其他兼容元模块并重启后重试；仍失败请提交 issue。'
  ui_print "- KernelSU mount engine: $thor_mount_engine"
  thor_prepare_profiles install
  thor_profile_result=$?
  if [ "$thor_profile_result" != 0 ]; then
    [ -z "$thor_transaction" ] || cat "$thor_transaction"/*.log 2>/dev/null
    case "$thor_profile_result" in
      2) thor_fail E_HOME '无法确定当前默认桌面 / HOME resolution failed.' '设置主用户的默认桌面后重试；仍失败请提交 issue。' ;;
      3) thor_fail E_PROFILE_BACKUP '无法创建配置备份 / Profile backup unavailable.' '检查 /data 空间和权限；没有备份不会修改配置。' ;;
      6) thor_fail E_NEW_APP_POLICY '相机尚无 UID，首次注册会继承隐藏挂载 / New camera would inherit hidden mounts.' '当前通用接口无法预配置尚未注册的相机；本组合不能保证首次安装，请提交 issue 申请适配，不要强刷。' ;;
    esac
    thor_fail E_APP_MOUNT "相机/桌面挂载策略无法安全兼容 / App policy rejected (stage $thor_profile_result)." \
      '详细日志区分 root 授权、卸载模块、API 权限或配置格式；若接口仅限管理器，需要将相机和当前桌面的“卸载模块”关闭、root 保持关闭后重试。无法配置请提交 issue。'
  fi
elif [ -n "$MAGISK_VER" ] && command -v magisk >/dev/null 2>&1 && magisk -v >/dev/null 2>&1; then
  thor_root_transport=magisk
  thor_mount_engine=magisk-module-contract
else
  thor_fail E_KSU_TRANSPORT 'KernelSU 通用接口不可用 / KernelSU ioctl unavailable.' '可能是旧版 prctl 内核、接口受限或管理器与内核不匹配；请提交报告。'
fi
[ "$camera_hal_payload" = system/vendor/lib64/hw/camera.qcom.so ] || \
  cp -f "$MODPATH/$camera_hal_payload" "$MODPATH/system/vendor/lib64/hw/camera.qcom.so" || thor_fail E_HAL_COPY '无法选择 HAL / HAL copy failed.' '检查空间和文件权限。'
camera_selected_hash=$(sha256sum "$MODPATH/system/vendor/lib64/hw/camera.qcom.so"); camera_selected_hash=${camera_selected_hash%% *}
[ "$camera_selected_hash" = "$camera_patched_hal_hash" ] || thor_fail E_HAL_HASH '选定 HAL 校验失败 / Selected HAL mismatch.' '请重新下载并提交安装输出。'
printf 'api=%s\nprofile=%s\napp_domain=%s\ndriver_sha256=%s\nhal_sha256=%s\nroot_transport=%s\n' \
  "$thor_system_api" "$camera_profile" "$camera_app_domain" "$camera_driver_hash" "$camera_patched_hal_hash" "$thor_root_transport" > "$MODPATH/compatibility-profile.prop"
camera_allowlist=$(getprop persist.vendor.camera.privapp.list)
case ",$camera_allowlist," in *,com.android.camera,*) ;; *) camera_allowlist="${camera_allowlist:+$camera_allowlist,}com.android.camera" ;; esac
printf '\npersist.vendor.camera.privapp.list=%s\n' "$camera_allowlist" >> "$MODPATH/system.prop"
set_perm_recursive "$MODPATH" 0 0 0755 0644
chcon u:object_r:vendor_file:s0 "$MODPATH/system/vendor/lib64/hw/camera.qcom.so" || thor_fail E_HAL_LABEL 'HAL 标签失败 / HAL label failed.' '请提交 ROM/SELinux 信息。'
chcon u:object_r:vendor_file:s0 "$MODPATH/system/vendor/lib64/libmis_plugin_vidhance.so" || thor_fail E_PLUGIN_LABEL '防抖库标签失败 / Plugin label failed.' '请提交 ROM/SELinux 信息。'
for script in "$MODPATH"/*.sh "$MODPATH/bin/ksu-mount-guard"; do set_perm "$script" 0 0 0755; done
. "$MODPATH/prepare-contexts.sh"
prepare_camera_contexts "$MODPATH" || thor_fail E_SEAPP '无法生成相机应用域映射 / SELinux mapping unavailable.' '请提交 ROM 完整版本；不要关闭 SELinux。'
rm -f "$MODPATH/skip_mount"
touch "$MODPATH/refresh-pending"
touch "$MODPATH/system/priv-app/MiuiCamera"
thor_report ACCEPTED '安装前检查通过；重启后需验证实际挂载 / Preflight passed; boot checks pending.' \
  '重启后点击模块操作可查看精简报告；请完成实机测试。' > "$THOR_STATE/install-report.txt"
chmod 0600 "$THOR_STATE/install-report.txt"
thor_profiles_active=false
ui_print '- Compatibility preflight passed; no manager-name whitelist.'
ui_print '- 重启后定向刷新相机缓存并检查实际挂载 / Targeted cache and mount checks after reboot.'
ui_print '- 首次打开授予普通相机/麦克风/媒体权限；不要给相机或桌面授予 root。'
