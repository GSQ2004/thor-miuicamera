# v1.0.1 模块兼容性

目标是所有 KernelSU 系列管理器均可参与能力检测，而不是维护管理器名称、包名或版本白名单。
**这不等于所有分支已经实测，也不等于所有组合都能零配置。** 相机硬件仍限于 `thor` 与已核对的 Android 16/17 驱动、HAL、系统库组合。

## 安装和启动检查

- 优先读取系统 `build.prop` 的实际 SDK，避免设备伪装属性把 Android 17 误判成 16。
- 校验完整包、架构、设备、相机驱动/HAL/libgui、包名冲突、SELinux 映射。
- 探测 KernelSU 的 ioctl 能力及已启用的 metamodule 挂载契约，不指定挂载元模块品牌。
- 每次从系统包映射解析相机和默认 HOME 的 UID，拒绝修改共享 UID，绝不将其他应用一起放行。
- 只处理相机和当前桌面两个应用；不授予 root、不改变全局卸载模块开关、不冒充管理器、不改写管理器私有数据库。
- 若内核开放已核对的 v4 配置接口，则备份原值，只关闭这两个应用的非 root 配置中的 `use_default` / `umount_modules`，并回读验证；若有公开 `ksud profile get/set`，可使用其 JSON 接口。失败时尝试恢复原配置并核验。
- 配置写接口不可用但有效挂载设置已正确时，允许安装，并记录 `effective-policy-verified`。若有效设置会隐藏挂载，明确拒绝，避免假成功。
- 重启后再次验证策略、全局 APK 哈希及已运行目标进程中的 APK 可见性；只在发现旧命名空间时重启目标应用。
- 每次开机先检查原驱动组合；ROM 更新不匹配时写入 `skip_mount`，提示禁用并重新安装选择补丁。挂载元模块必须遵守标准 `skip_mount` 契约。

## 仍不能自动处理的组合

| 情况 | 行为 |
| --- | --- |
| 仅有旧 prctl 接口，无法访问 ioctl | `E_KSU_TRANSPORT`，拒绝安装并提示提交 issue |
| 没有启用的 metamodule 接口，或仅有未经验证的内置挂载实现 | `E_MOUNT_ENGINE`，不按管理器品牌判断 |
| 管理器专属配置接口、当前相机/桌面隐藏挂载 | `E_APP_MOUNT`，日志包含 `E_PROFILE_ACCESS` 等具体原因；需要管理器内关闭这两项卸载模块，不能由模块越权修改 |
| 全新安装尚无相机 UID、默认会隐藏新应用挂载 | 确认默认策略后继续检查桌面，重启注册相机后再检查。解锁后按安装提示关闭相机的“卸载模块”。无法确认策略时仍报 `E_NEW_APP_POLICY` |
| 相机或桌面已获 root | `E_APP_ROOT`，要求撤销该授权，不改动其他授权 |
| 未知 UAPI / 配置结构 | 不按猜测写配置；只在有效策略已正确时接受，否则拒绝 |
| 非主用户安装 | `E_USER`；多用户暂未完成适配 |

当前本机 BakaSU 的配置写接口仅限管理器，已正确的相机/桌面设置可以通过检测；这不能证明其他 KernelSU 分支均已实测。
KernelSU 的安全边界和分支差异意味着，**目前不能承诺所有管理器均“无须任何手动配置”。**

## 定向缓存刷新

安装标记一次性刷新；开机前只备份、移除 `MiuiCamera-数字-哈希` 的相机解析缓存，排除覆盖包和其他应用。同步刷新模块内相机目录时间戳。
解锁后对已识别的 Launcher3/Trebuchet `app_icons.db` 使用 SQLite 事务，仅备份和删除主用户 `com.android.camera/` 的图标行。
保留其他应用、其他用户图标、桌面布局及应用数据；保留数据库与 journal/WAL 的 UID/GID、权限和 SELinux 标签。
未知桌面数据库结构不直接改写，会输出警告/错误与 issue 引导。不能保证所有第三方桌面自动刷新图标。
普通相机、麦克风和媒体权限仍由用户按系统弹窗授予。

## 报告和 issue

安装失败时输出错误代码、实际原因、下一步建议和 [提交兼容性 issue](https://github.com/GSQ2004/thor-miuicamera/issues/new?template=compatibility.yml) 的链接。
精简报告保存在 `/data/adb/thor_miuicamera/install-report.txt`、`runtime-report.txt`；备份放在同目录的私有子目录。
配置备份会保留；卸载模块不会擅自覆盖后来手动调整的应用配置，如需还原请先检查备份与当前设置。
模块“操作”按钮可重新检查并显示报告。报告不包含设备序列号、账号、完整应用列表或密钥，也不会自动上传。
填写 issue 前仍应检查内容；无需上传整个 `/data/adb` 或数据库备份。
旧版操作按钮的相机诊断日志继续保留在模块 `diagnostics/`，仅按需提供相关片段。

## 接口来源与验证边界

- [KernelSU 应用配置说明](https://kernelsu.org/guide/app-profile.html)
- [KernelSU 模块与挂载说明](https://kernelsu.org/guide/module.html)
- [上游 UAPI 定义](https://github.com/tiann/KernelSU/blob/main/uapi/supercall.h)、[应用配置结构](https://github.com/tiann/KernelSU/blob/main/uapi/app_profile.h)
- [上游接口权限检查](https://github.com/tiann/KernelSU/blob/main/kernel/supercall/dispatch.c)
- [BakaSU 接口权限检查](https://github.com/Baka-SU/BakaSU/blob/main/kernel/supercall/dispatch.c)
- [KernelSU-Next 公开 CLI 配置接口](https://github.com/KernelSU-Next/KernelSU-Next/blob/dev/userspace/ksud/src/profile.rs)

本地已完成安装拒绝路径、模拟内核接口/回滚、隔离的 Android SQLite 和 CLI 测试。
v1.0.1 在 LineageOS 24.0（20261226）复测了高倍率取景。使用 SukiSU-Nova 3.0.1 时仍需手动配置相机和桌面的挂载。

v1.0.0 沿用 0.1.8-rc2 的运行文件。Android 17、KernelSU、Hybrid Mount 6.2.6（OverlayFS）组合已完成升级、重启、拍照、录像、防抖及高倍取景测试。首次开机检查曾报 E_SHARED_UID，解锁后在模块中点击“操作”复查得到 READY。
