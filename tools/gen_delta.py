#!/usr/bin/env python3
"""以上一版 Release APK 为底包生成 BSDIFF40 差分包，供应用内差量更新。

产物：
  patch-<fromBuild>-<toBuild>.bsdiff
  delta.json  （gen_version.py 读取后写进 version.json 的 patches 字段）
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = 'gjgffugf/ms-app'
NEW_APK = ROOT / 'build/app/outputs/flutter-apk/app-release.apk'
DELTA_JSON = ROOT / 'delta.json'


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def api(path: str):
    req = urllib.request.Request(
        'https://api.github.com/repos/' + REPO + path,
        headers={
            'Authorization': 'Bearer ' + os.environ.get('GH_TOKEN', ''),
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'ms-app-ci',
        })
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def download(url: str, dest: Path):
    req = urllib.request.Request(url, headers={
        'Authorization': 'Bearer ' + os.environ.get('GH_TOKEN', ''),
        'User-Agent': 'ms-app-ci',
    })
    with urllib.request.urlopen(req, timeout=300) as r, dest.open('wb') as f:
        shutil.copyfileobj(r, f, 1 << 20)


def main():
    DELTA_JSON.write_text(json.dumps({'patches': []}))
    if not NEW_APK.exists():
        print('新 APK 不存在，跳过差分包')
        return 0
    build = int(re.search(r'^version:\s*\S+\+(\d+)',
                          (ROOT / 'pubspec.yaml').read_text(), re.M).group(1))
    try:
        releases = api('/releases?per_page=20')
    except Exception as e:
        print('获取历史 Release 失败，跳过差分包:', e)
        return 0

    # 找最近一个带 APK 且 build 号小于当前的历史版本。
    # tag 形如 v0.1.3（不含 +N），真实构建号在 version.json 资产里。
    cands = []
    tmp = ROOT / 'build/old-version.json'
    for r in releases:
        if r.get('draft'):
            continue
        assets = r.get('assets', [])
        apk = next((a for a in assets if a['name'] == 'app-release.apk'), None)
        vj = next((a for a in assets if a['name'] == 'version.json'), None)
        if not apk or not vj:
            continue
        try:
            download(vj['browser_download_url'], tmp)
            b = int(json.loads(tmp.read_text()).get('build', 0))
        except Exception as e:
            print('读取历史版本清单失败', r.get('tag_name'), e)
            continue
        if 0 < b < build:
            cands.append((b, r['tag_name'], apk))
    cands.sort(key=lambda x: -x[0])
    if not cands:
        print('没有可用的历史底包（需上一版同时含 app-release.apk / version.json），跳过差分包')
        return 0
    from_build, from_tag, asset = cands[0]
    old = ROOT / 'build/old-release.apk'
    old.parent.mkdir(parents=True, exist_ok=True)
    try:
        download(asset['browser_download_url'], old)
    except Exception as e:
        print('历史 APK 下载失败，跳过差分包:', e)
        return 0
    if old.stat().st_size < 1000000:
        print('历史 APK 异常，跳过差分包')
        return 0

    patch = ROOT / f'patch-{from_build}-{build}.bsdiff'
    try:
        subprocess.run(['bsdiff', str(old), str(NEW_APK), str(patch)], check=True,
                       timeout=900)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, FileNotFoundError) as e:
        print('bsdiff 失败，跳过差分包:', e)
        if patch.exists():
            patch.unlink()
        return 0

    if not patch.exists() or patch.stat().st_size == 0:
        print('差分包为空，跳过')
        return 0
    # 差分包比完整包还大就没意义了
    if patch.stat().st_size >= NEW_APK.stat().st_size * 0.9:
        print('差分包收益过低，跳过')
        patch.unlink()
        return 0

    data = {'patches': [{
        'from': from_build,
        'to': build,
        'file': patch.name,
        'size': patch.stat().st_size,
        'baseSha256': sha256(old),
        'targetSha256': sha256(NEW_APK),
        'fromTag': from_tag,
    }]}
    DELTA_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')
    with open(os.environ['GITHUB_ENV'], 'a') as f:
        f.write(f'DELTA_FILE={patch}\n')
    print(json.dumps(data, ensure_ascii=False))
    return 0


if __name__ == '__main__':
    sys.exit(main())
