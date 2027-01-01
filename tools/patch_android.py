#!/usr/bin/env python3
"""把 flutter create 生成的 Android 壳改造成 MS App 所需配置。

CI 里 Android 壳不入库（.gitignore 忽略 /android/），每次构建重新生成，
本脚本负责：覆盖 Manifest / FileProvider 路径、注入签名配置、写入原生安装桥。
"""
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OVR = ROOT / 'android_overrides'
AND = ROOT / 'android'

PROPS = '''def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new java.io.FileInputStream(keystorePropertiesFile))
}

'''

SIGNING = '''    signingConfigs {
        release {
            if (keystorePropertiesFile.exists()) {
                keyAlias keystoreProperties['keyAlias']
                keyPassword keystoreProperties['keyPassword']
                storeFile file(keystoreProperties['storeFile'])
                storePassword keystoreProperties['storePassword']
            }
        }
    }

'''


def copy_overrides():
    for rel in ('app/src/main/AndroidManifest.xml', 'app/src/main/res/xml/filepaths.xml'):
        dst = AND / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(OVR / rel, dst)
        print('override:', rel)


def patch_gradle():
    groovy = AND / 'app/build.gradle'
    kts = AND / 'app/build.gradle.kts'
    g = groovy if groovy.exists() else kts
    s = g.read_text()
    print('patch:', g.relative_to(ROOT))

    if g == kts:
        s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23', s)
        s = s.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = signingConfigs.getByName("release")')
        props = '''import java.util.Properties
import java.io.FileInputStream
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) keystoreProperties.load(FileInputStream(keystorePropertiesFile))

'''
        signing = '''    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

'''
        s = s.replace('android {', props + 'android {\n' + signing, 1)
        deps = '''
dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
}
'''
    else:
        s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23', s)
        s = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 23', s)
        s = s.replace('signingConfig = signingConfigs.debug', 'signingConfig = signingConfigs.release')
        s = s.replace('signingConfig signingConfigs.debug', 'signingConfig signingConfigs.release')
        s = s.replace('android {', PROPS + 'android {\n' + SIGNING, 1)
        deps = '''
dependencies {
    implementation "androidx.core:core-ktx:1.13.1"
}
'''
    # Flutter 模板一般自带 compileOptions；仅在其存在时开启 desugaring 支持
    if 'coreLibraryDesugaringEnabled' not in s and 'compileOptions {' in s:
        idx = s.find('compileOptions {')
        if idx >= 0:
            insert = idx + len('compileOptions {')
            s = s[:insert] + '\n        coreLibraryDesugaringEnabled true' + s[insert:]
            deps = deps.replace('\n}', '\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.0.4"\n}') \
                if g == groovy else deps.replace('\n}', '\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")\n}')

    if 'dependencies {' not in s and 'dependencies{' not in s:
        s += '\n' + deps
    elif 'androidx.core:core-ktx' not in s:
        idx = s.find('dependencies {')
        if idx < 0:
            idx = s.find('dependencies{')
        s = s[:idx] + deps + s[idx:]

    g.write_text(s)


def patch_settings():
    """audio_session 0.2.x 使用 Kotlin 2.x 的 compilerOptions DSL，需同步提升 KGP。"""
    for name in ('settings.gradle', 'settings.gradle.kts'):
        f = AND / name
        if not f.exists():
            continue
        s = f.read_text()
        orig = s
        s = re.sub(r'(id\s+["\']org\.jetbrains\.kotlin\.android["\']\s+version\s+)["\'][\w.\-]+["\']',
                   r'\1"2.1.0"', s)
        s = re.sub(r'(ext\.kotlin_version\s*=\s*)["\'][\w.\-]+["\']', r'\1"2.1.0"', s)
        if s != orig:
            f.write_text(s)
            print('kotlin plugin -> 2.1.0 in', name)
        else:
            print('kotlin plugin 声明未匹配，保持模板版本:', name)
        break


def patch_main_activity():
    kdir = AND / 'app/src/main/kotlin'
    files = list(kdir.rglob('MainActivity.kt'))
    if not files:
        raise SystemExit('未找到生成的 MainActivity.kt')
    target = files[0]
    pkg = re.search(r'^package\s+([\w.]+)', target.read_text(), re.M)
    if not pkg:
        raise SystemExit('无法解析 MainActivity 包名')
    tpl = (OVR / 'MainActivity.kt.tpl').read_text()
    target.write_text(tpl.replace('@PACKAGE@', 'package ' + pkg.group(1)))
    print('override:', target.relative_to(ROOT), 'package=', pkg.group(1))


if __name__ == '__main__':
    copy_overrides()
    patch_gradle()
    patch_settings()
    patch_main_activity()
    print('Android 壳配置完成')
