# Thor MIUI Camera v1.0.1 · ROM 内置版

本版同步模块版的高倍率取景修复，APK versionCode 为 610006109。升级时请替换完整目录并重新编译。

此包供小米 12S Ultra（`thor`，arm64）的 ROM 维护者接入 Android 源码并编译。相机内置后，用户无需安装 root 管理器或挂载元模块。普通用户可在同一发布页下载模块版。[v1.0.1 发布与附件](https://github.com/GSQ2004/thor-miuicamera/releases/tag/v1.0.1)

## 使用已导出的内置版

将内置版 ZIP 和同名 `.zip.sha256` 放在同一目录。下列示例适用于 Linux ROM 编译环境。请将 `/path/to/android` 换为实际源码根目录，确认目标 `vendor/xiaomi/thor-miuicamera` 尚不存在，并为已有集成保留备份。

```sh
sha256sum -c thor-miuicamera-ROM-INTEGRATION-v1.0.1.zip.sha256
mkdir -p /path/to/android/vendor/xiaomi
unzip thor-miuicamera-ROM-INTEGRATION-v1.0.1.zip -d /path/to/android/vendor/xiaomi
cd /path/to/android/vendor/xiaomi/thor-miuicamera
sha256sum -c SHA256SUMS
```

1. 在目标设备的产品 makefile 中引入相机。

   ```make
   $(call inherit-product, vendor/xiaomi/thor-miuicamera/product.mk)
   ```

2. 在设备的 `BoardConfig.mk` 中引入随包策略目录。

   ```make
   include vendor/xiaomi/thor-miuicamera/BoardConfig.mk
   ```

3. 对照 `properties.example` 合并设备属性。在已有的 `persist.vendor.camera.privapp.list` 中追加 `com.android.camera`，保留其他包名。每项属性保留一处定义。
4. 检查设备树里占用 `com.android.camera` 的其他 APK，以及重复安装到同一路径的库、权限 XML 和设备特性文件。将冲突项合并后，按目标 ROM 的正常流程编译系统和策略。测试内置版时先取消旧相机模块的挂载。
5. 检查 SELinux 配置。本附件预设 `platform_app`，请核对目标 ROM 是否提供并适用该域。策略引用的 `vendor_hal_camerapostproc_xiaomi*`、`vendor_hal_qspmhal_client` 等类型和属性须由设备策略提供。若需要其他应用域，请按下节重新导出，核对生成的 `sepolicy/seapp_contexts` 和 `sepolicy/thor_camera.te`。

主相机按预处理 APK 导入 system 特权应用目录，权限 XML 同在 system；覆盖 APK 单独导入 product。构建保留原签名，维护者需在目标分支核对 Soong 对预处理 APK 的校验。各闭源库使用 `cc_prebuilt_library_shared`，预编译项的 `check_elf_files: false` 仅作用于构建期校验。请在目标系统核对私有 ABI、动态链接依赖和 SELinux 强制模式下的访问权限。

## 按目标设备树重新导出

发布附件的 `integration-report.json` 记录了目标目录、应用域及 `hal_profile=rom`。默认沿用目标 ROM 的相机 HAL、防抖插件和 campostproc 服务。请确认它们与相机 JNI 配套。

如需更改路径、应用域或 HAL 配置，请克隆与发布附件配套的源码标签，下载同一发布页中的完整模块 ZIP，执行以下命令。示例假定模块 ZIP 已放在克隆目录的上一级，并使用全新的输入、输出目录。

```sh
git clone --branch v1.0.1 --single-branch https://github.com/GSQ2004/thor-miuicamera.git
cd thor-miuicamera
python3 -m zipfile -e ../thor-miuicamera-MODULE-v1.0.1.zip work/rom-input
python3 scripts/export_rom.py --module work/rom-input --output output/thor-rom \
  --app-domain platform_app --tree-path vendor/xiaomi/thor-miuicamera --hal-profile rom
```

将 `output/thor-rom` 的内容放入所选的 `--tree-path`，再按上节接入。若目标 ROM 的策略定义要求 `platform_app_36` 或其他已定义域，替换 `--app-domain`。设备树确需使用项目补丁 HAL 时，导出器另提供 `android16-crdroid1210` 和 `android17-lineage24`。请先核对目标 HAL 和驱动是否匹配对应配置，并避免重复打包 vendor 库。[驱动与 HAL 配置](https://github.com/GSQ2004/thor-miuicamera/blob/v1.0.1/sources.json)

## 验证范围

v1.0.1 通用内置包已校验导出内容、APK 和文件摘要。目标 ROM 的 Soong 编译、策略合并、开机和实拍验证仍由维护者完成。建议在 SELinux 强制模式下检查相机域、预览、照片保存、普通录像与声音、超级防抖/PRO 和高倍率取景小窗。若遇到 campostproc 创建会话失败，请提交目标 ROM 版本、域与相关错误日志。[项目 Issues](https://github.com/GSQ2004/thor-miuicamera/issues)

原厂材料及上游许可信息见包内 `NOTICE.md` 和 `LICENSES/`。
