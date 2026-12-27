# Thor MIUI Camera

<img src="assets/camera-icon.svg" alt="Thor Camera 原创相机图标" width="96" />

为小米 12S Ultra（`thor`）适配的 MIUI 相机，支持已核对的 Android 16 / 17 驱动组合。
保留徕卡风格、录像防抖和高倍率辅助取景小窗，桌面使用本项目原创的相机图标。

> [!NOTE]
> **作者碎碎念：**开发这个项目的契机是我手上有一部12SU的备用机，想刷类原生却苦于类原生的刷机包自带的相机都有问题（比如录像卡死）。于是用Codex把相机移植了。由于本人并不懂编程，所以该项目的代码全部由Codex编写+一部分反编译。目标嘛~~能用就行。手搓移植的大手子请不要拷打我(ToT)
>
> **关于成果：**基本实现了相机移植，我自己没试出问题；貌似还歪打正着地修复了自带相机的卡死问题(～￣▽￣)～
>
> 总之，欢迎下载试用。如果遇到问题欢迎提交issue

## v1.0.1 正式版下载

两版同步修复高倍率取景卡死。模块版新增 LineageOS 24.0（20261226）驱动适配，首次安装可在相机注册后复查挂载。[完整更新日志](CHANGELOG.md)

| 使用场景 | 下载 | 安装方式 |
| --- | --- | --- |
| 在已有系统上安装相机 | [模块版 ZIP](https://github.com/GSQ2004/thor-miuicamera/releases/download/v1.0.1/thor-miuicamera-MODULE-v1.0.1.zip) | 在 root 管理器中安装并重启。KernelSU 需要先启用挂载元模块。 |
| 将相机随 ROM 一起编译 | [ROM 内置版 ZIP](https://github.com/GSQ2004/thor-miuicamera/releases/download/v1.0.1/thor-miuicamera-ROM-INTEGRATION-v1.0.1.zip) | 解压到 ROM 源码树，按[集成说明](docs/ROM-INTEGRATION.md)接入产品配置并编译。内置后使用相机无需 root 或元模块。 |

两个 ZIP 各有独立的 SHA-256 校验文件。[v1.0.1 全部附件](https://github.com/GSQ2004/thor-miuicamera/releases/tag/v1.0.1)

## 模块版兼容范围

| 环境 | 验证情况 |
| --- | --- |
| Android 17 / API 37，LineageOS 24.0（20261226），Hybrid Mount 6.3.0 | 已实机复测 rc3 的高倍率取景卡死修复。v1.0.1 模块运行文件与 rc3 一致。 |
| Android 17 / API 37，KernelSU + Hybrid Mount 6.2.6（OverlayFS） | v1.0.0 沿用已实测的 0.1.8-rc2 运行文件。从旧版升级并重启后，拍照、普通录像、超级防抖、防抖 PRO、保存、回放、声音及 20 倍以上辅助取景小窗均正常。 |
| Android 16 / API 36，crDroid 12.10（20260530），KernelSU-Next + Magic Mount-RS | 已核对驱动配置，0.1.7 有安装、重启和实拍记录。v1.0.1 本轮未在此组合重测。 |

安装器会核对相机驱动、HAL 和系统库的哈希。其他 ROM 可提交完整版本和兼容性报告。[兼容配置与哈希](sources.json) · [兼容性说明](docs/COMPATIBILITY.md) · [历史实测记录](docs/VALIDATION.md)

## 安装模块版

1. 确认设备为 `thor`、系统原有相机可用。KernelSU 用户请先安装适配当前分支的挂载元模块并重启。
2. 在 root 管理器中安装上表的模块版 ZIP。旧版用户可以覆盖升级，模块 ID 为 `thor_miuicamera_los24`。
3. 若报 `E_APP_MOUNT`，请在管理器里关闭相机（`com.android.camera`）和当前默认桌面的“卸载模块”，两者的 Root 授权保持关闭，再重试安装。
4. 重启并解锁后，点击模块的“操作”查看挂载报告。首次打开相机时，按需授予相机、麦克风和媒体权限。

**已知现象**　Android 17 实测中，开机后的首次检查报过 `E_SHARED_UID`，解锁后点击“操作”复查得到 `READY`。若复查仍报错，请附精简报告、ROM 版本和挂载方式[提交 issue](https://github.com/GSQ2004/thor-miuicamera/issues/new?template=compatibility.yml)。

升级 ROM、切换 Android 大版本或更换相机驱动前，请先禁用相机模块，更新后重新安装以匹配驱动配置。

## ROM 内置版

内置版面向维护 `thor / arm64` 的 ROM 开发者，提供 Android 构建配置、应用及依赖、权限与 SELinux 集成示例。默认沿用目标 ROM 的相机 HAL。导出和包内容经过离线校验；目标 ROM 的策略编译、首次启动和各拍摄模式仍需维护者实机验证。[ROM 源码集成说明](docs/ROM-INTEGRATION.md)

## 已完成的修复

- 补齐新版 `CaptureResultExtras` 接口，适配首次权限流程和图库跳转。
- 修补应用端 JNI 的 libgui ABI 差异，并补入兼容 shim。
- 为 Android 16 / 17 分别选用已核对的 HAL，修正三个 ISPv3 电源控制命令，恢复录像切换。
- 补齐 Vidhance MIS 插件，恢复超级防抖和 PRO。
- 用 PRIVATE ImageReader / ImageWriter 桥接保留原尺寸辅助流，恢复长焦取景小窗和定位白框。
- 按系统版本生成相机 seapp 映射及相应规则，SELinux 保持强制模式。

模块挂载 APK、应用库、HAL 和配置；不刷写内核或整个 vendor 分区。
SELinux 规则使用 ROM 中已有的应用域，会作用于同域应用，并非独立新建的相机域。

## 排查与卸载

- 如果图标存在但应用立即退出，检查 root 管理器是否对相机开启了“卸载模块 / 隐藏模块挂载”。相机进程需要能读取自己的 APK 和依赖。
- 如果启动器显示通用图标，检查启动器是否能读取模块 APK；不必给启动器或相机授予 root。
- 管理器的模块“操作 / Action”按钮将日志写入 `/data/adb/modules/thor_miuicamera_los24/diagnostics/`。
- 也可运行 `scripts/collect-device.ps1` 收集 ADB 日志。提交问题前检查日志中的设备及应用信息，不必上传照片或视频。
- 正常退出：在管理器禁用或卸载模块后重启。

已有可用的 ADB 和 shell root 时，可单独禁用本模块：

```text
adb shell su -c "touch /data/adb/modules/thor_miuicamera_los24/disable"
adb reboot
```

## 源码与材料

仓库提供构建脚本、补丁逻辑、Java 缓冲桥接、原生 shim 和模块模板。
原厂 APK、原生库、ROM 镜像、构建工具、签名私钥和个人调试数据不纳入 Git。
构建所需原厂材料及 SHA-256 见 [构建说明](docs/BUILDING.md) 和 [sources.json](sources.json)。

Release 包含必要的原厂应用及依赖；这些组件和相机内置品牌资源的权利仍归各自权利人。
本项目与 Xiaomi、Leica、LineageOS、crDroid 无官方关联。代码来源与许可范围见 [NOTICE.md](NOTICE.md)。

## 参考

- [LineageOS thor Wiki](https://wiki.lineageos.org/devices/thor/)
- [LineageOS thor 设备树](https://github.com/LineageOS/android_device_xiaomi_thor)
- [cupid-development 相机移植与补丁](https://github.com/cupid-development/android_device_xiaomi_miuicamera-cupid)
- [Magisk 模块指南](https://topjohnwu.github.io/Magisk/guides.html)
- [KernelSU 模块指南](https://kernelsu.org/guide/module.html)
