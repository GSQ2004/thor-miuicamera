"""Build the root-only compatibility helpers with the project's Android SDK/NDK."""
from pathlib import Path
import subprocess
import zipfile
import tempfile


def build_helpers(root: Path, sdk: Path, ndk: Path, tools: str, work: Path, module: Path):
    work.mkdir(parents=True, exist_ok=True)
    # Fresh directories prevent stale classes (including test harnesses) entering the module.
    classes = Path(tempfile.mkdtemp(prefix='classes-', dir=work))
    dex = Path(tempfile.mkdtemp(prefix='dex-', dir=work))
    android = sdk/'platforms/android-37.0/android.jar'
    def run(*args):
        subprocess.run([str(a) for a in args], check=True)
    run('javac', '--release', '8', '-Xlint:all,-options', '-classpath', android,
        '-d', classes, root/'java/ThorCompatibility.java')
    run(sdk/f'build-tools/{tools}/d8.bat', '--min-api', '29', '--lib', android,
        '--output', dex, *sorted(classes.rglob('*.class')))
    (module/'lib').mkdir(exist_ok=True)
    with zipfile.ZipFile(module/'lib/compat-helper.jar', 'w', zipfile.ZIP_DEFLATED) as jar:
        jar.write(dex/'classes.dex', 'classes.dex')
    (module/'bin').mkdir(exist_ok=True)
    run(ndk/'toolchains/llvm/prebuilt/windows-x86_64/bin/clang.exe',
        '--target=aarch64-linux-android26', '-O2', '-Wall', '-Wextra', '-Werror',
        '-fPIE', '-pie', '-Wl,-z,max-page-size=16384', root/'native/ksu_mount_guard.c',
        '-o', module/'bin/ksu-mount-guard')
