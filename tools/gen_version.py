#!/usr/bin/env python3
"""构建完成后生成 App 检查更新用的 version.json 与 Release 说明。"""
import json
import os
import re
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
pubspec = (ROOT / 'pubspec.yaml').read_text()
raw = re.search(r'^version:\s*(\S+)', pubspec, re.M).group(1)
version, _, build = raw.partition('+')
build = int(build or 1)
tag = 'v' + version
apk = ROOT / 'build/app/outputs/flutter-apk/app-release.apk'
size = apk.stat().st_size if apk.exists() else 0
changelog = os.environ.get('CHANGELOG', '').strip() or (
    '• 洛雪星海音源在线导入与自动重载\n'
    '• 网易云 / 酷狗聚合搜索，音质切换与自动降档\n'
    '• 通知栏控制、歌词、收藏、歌单、睡眠定时\n'
    '• 默认 / 液态玻璃双主题与克制的过渡动画\n'
    '• 检查更新（gh-proxy.com）与安装包下载（v4.gh-proxy.com）'
)

data = {
    'version': version,
    'build': build,
    'tag': tag,
    'apk': 'app-release.apk',
    'size': size,
    'changelog': changelog,
    'date': datetime.now(timezone(timedelta(hours=8))).strftime('%Y-%m-%d %H:%M:%S UTC+8'),
    'repo': 'gjgffugf/ms-app',
    'check_proxy': 'https://gh-proxy.com/',
    'download_proxy': 'https://v4.gh-proxy.com/',
}
(ROOT / 'version.json').write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')

body = f"## MS 音乐 {version} (+{build})\n\n{changelog}\n\n" \
       f"**安装包**：`app-release.apk`（{(size / 1048576):.1f} MB）  \n" \
       f"**加速下载**：https://v4.gh-proxy.com/https://github.com/gjgffugf/ms-app/releases/download/{tag}/app-release.apk\n\n" \
       f"应用内「设置 → 检查更新」通过 gh-proxy.com 读取 `version.json`，" \
       f"下载安装包走 v4.gh-proxy.com，下载完成后可直接唤起安装。\n"
(ROOT / 'RELEASE_BODY.md').write_text(body)
print(json.dumps(data, ensure_ascii=False))
