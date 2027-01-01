#!/usr/bin/env python3
"""把构建日志的关键信息压缩成一条 GitHub Actions 注解，便于远程排障。"""
import sys
from pathlib import Path

log = Path(sys.argv[1])
tag = sys.argv[2] if len(sys.argv) > 2 else 'DIAG'
lines = [l.rstrip() for l in log.read_text(errors='replace').splitlines()]
key = [l for l in lines if any(k in l for k in (
    'Error', 'error:', 'error ', 'FAILURE', 'What went wrong', 'Where:', 'Caused by',
    'Build file', 'Could not', 'cannot', 'Cannot', 'Exception', 'Unsupported',
    'line ', 'Because ', 'SDK version', 'Try ', 'Consider ',
))]
keep = key[-40:] + ['--- tail ---'] + lines[-90:]
text = '\n'.join(keep)
enc = text.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')
print(f'::{ "error" }::{tag} {enc[:14000]}')
