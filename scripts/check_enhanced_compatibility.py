"""Exercise installer refusals and reports in a sandbox; no phone or root required."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    shell = shutil.which('sh') or 'C:/Program Files/Git/usr/bin/sh.exe'
    with tempfile.TemporaryDirectory(prefix='thor-compat-') as temporary:
        work = Path(temporary)
        # These tests deliberately stop before a valid installation can mutate profiles.
        for name, overrides, expected in [
            ('wrong-device', {'TEST_DEVICE': 'other'}, 'E_DEVICE'),
            ('wrong-arch', {'ARCH': 'arm'}, 'E_ARCH'),
            ('wrong-api', {'TEST_API': '35'}, 'E_ANDROID'),
            ('missing-apk', {}, 'E_PAYLOAD'),
            ('source-checksums', {'TEST_APK': 'yes'}, 'E_CHECKSUMS'),
            ('corrupt-payload', {'TEST_APK': 'yes', 'TEST_SUM': 'bad'}, 'E_PAYLOAD_HASH'),
            ('unknown-driver', {'TEST_APK': 'yes', 'TEST_SUM': 'valid'}, 'E_CAMERA_PROFILE'),
            ('package-conflict', {'TEST_PROFILE': 'known', 'TEST_CONFLICT': 'yes'}, 'E_PACKAGE_CONFLICT'),
            ('no-transport', {'TEST_PROFILE': 'known'}, 'E_KSU_TRANSPORT'),
            ('no-mount-engine', {'TEST_PROFILE': 'known', 'TEST_TRANSPORT': 'ok'}, 'E_MOUNT_ENGINE'),
            ('restricted-profile', {'TEST_PROFILE': 'known', 'TEST_TRANSPORT': 'ok', 'TEST_META': 'yes'}, 'E_APP_MOUNT'),
            ('new-hidden-camera', {'TEST_PROFILE': 'known', 'TEST_TRANSPORT': 'ok', 'TEST_META': 'yes', 'TEST_NEW_CAMERA': 'yes', 'TEST_HIDDEN': 'yes'}, 'E_APP_MOUNT'),
            ('new-unknown-policy', {'TEST_PROFILE': 'known', 'TEST_TRANSPORT': 'ok', 'TEST_META': 'yes', 'TEST_NEW_CAMERA': 'yes'}, 'E_NEW_APP_POLICY'),
            ('spoofed-sdk', {'TEST_PROFILE': 'known', 'TEST_API': '36', 'TEST_BUILD_API': '37'}, 'E_KSU_TRANSPORT'),
        ]:
            module = work/name
            module.mkdir()
            overrides = dict(overrides)
            if overrides.get('TEST_PROFILE'):
                overrides.update(TEST_APK='yes', TEST_SUM='valid')
            for script in ('customize.sh', 'support.sh'):
                text = (ROOT/'module'/script).read_text(encoding='utf-8')
                text = text.replace('THOR_STATE=/data/adb/thor_miuicamera',
                                    "THOR_STATE='"+(work/'state').as_posix()+"'")
                # Isolate the version source as well; production uses actual /system/build.prop.
                text = text.replace('/system/build.prop /system/system/build.prop', "'"+(module/'build.prop').as_posix()+"'")
                text = text.replace('/data/adb/metamodule', (module/'meta').as_posix())
                text = text.replace('/data/system/packages.list', (module/'packages.list').as_posix())
                (module/script).write_text(text, encoding='utf-8', newline='\n')
            (module/'module.prop').write_text('version=0.1.8-test\n')
            if overrides.get('TEST_BUILD_API'):
                (module/'build.prop').write_text('ro.build.version.sdk='+overrides['TEST_BUILD_API']+'\n', newline='\n')
            if overrides.get('TEST_APK'):
                apk = module/'system/priv-app/MiuiCamera/MiuiCamera.apk'
                apk.parent.mkdir(parents=True)
                apk.write_bytes(b'fixture')
                if overrides.get('TEST_SUM'):
                    import hashlib
                    digest = hashlib.sha256(apk.read_bytes()).hexdigest() if overrides['TEST_SUM'] == 'valid' else '0'*64
                    (module/'SHA256SUMS').write_text(digest+'  system/priv-app/MiuiCamera/MiuiCamera.apk\n', newline='\n')
            shutil.copy2(ROOT/'module/compatibility.sh', module/'compatibility.sh')
            (module/'bin').mkdir()
            (module/'bin/ksu-mount-guard').write_text('''#!/bin/sh
case "$1" in
  probe) [ "$TEST_TRANSPORT" = ok ] || exit 1; echo uapi=6; exit 0;;
  default) [ "$TEST_HIDDEN" != yes ] || echo default_umount_modules=1; exit 1;;
  *) echo 'E_PROFILE_ACCESS: manager-only profile interface; mounts hidden'; exit 1;;
esac
''', newline='\n')
            packages = 'com.android.launcher3 10131 x\n'
            if not overrides.get('TEST_NEW_CAMERA'): packages += 'com.android.camera 10176 x\n'
            (module/'packages.list').write_text(packages, newline='\n')
            if overrides.get('TEST_META'):
                (module/'meta').mkdir()
                (module/'meta/module.prop').write_text('metamodule=1\n', newline='\n')
                (module/'meta/metamount.sh').write_text('# fixture\n', newline='\n')
            harness = work/'harness.sh'
            harness.write_text('''
getprop() {
  case "$1" in ro.product.device) echo "${TEST_DEVICE:-thor}";; ro.build.version.sdk) echo "${TEST_API:-37}";; esac
}
sha256sum() {
  if [ "$TEST_PROFILE" = known ]; then
    case "$1" in
      /vendor/lib/modules/camera.ko) echo '6ce5312377c01802a1e271a2e9b499783dfb751e590618ed1609f2f422f55a2f  fixture'; return;;
      /vendor/lib64/hw/camera.qcom.so) echo '26ad8ccef40638c48cd595f1bc3ed835d0b5e754d8d173ef8b374c566396ba07  fixture'; return;;
    esac
  fi
  command sha256sum "$@"
}
pm() { [ "$TEST_CONFLICT" != yes ] || echo package:/data/app/conflict/base.apk; }
cmd() {
  case "$1" in activity) echo 0;; package) echo com.android.launcher3/.Launcher;; esac
}
id() { echo 0; }
ui_print() { printf '%s\\n' "$*"; }
abort() { printf '%s\\n' "$*"; exit 77; }
. "$MODPATH/customize.sh"
exit 98
''', newline='\n')
            env = dict(os.environ, MODPATH=module.as_posix(), BOOTMODE='true', ARCH='arm64')
            env.update(overrides)
            if os.name == 'nt': env['PATH'] = str(Path(shell).parent) + os.pathsep + env.get('PATH', '')
            result = subprocess.run([shell, str(harness)], env=env, text=True, encoding='utf-8', capture_output=True)
            assert result.returncode == 77, (name, result.stdout, result.stderr)
            assert '['+expected+']' in result.stdout, (name, result.stdout)
            assert 'issues/new?template=compatibility.yml' in result.stdout
            assert (work/'state/install-report.txt').exists(), (name, result.stdout, result.stderr)
            report = (work/'state/install-report.txt').read_text(encoding='utf-8')
            assert 'result='+expected in report
            if name == 'new-hidden-camera': assert '相机将在重启后注册' in result.stdout and 'stage 5' in result.stdout
            if name == 'restricted-profile': assert 'E_PROFILE_ACCESS' in report
            if name == 'spoofed-sdk': assert 'api_actual=37' in report and 'api_property=36' in report
            assert all(secret not in report.lower() for secret in ('serial=', 'fingerprint=', 'account=', 'token='))
            print('PASS:', name, expected, 'with actionable issue report')


if __name__ == '__main__':
    main()
