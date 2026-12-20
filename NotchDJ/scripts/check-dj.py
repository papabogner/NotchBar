#!/usr/bin/env python3
"""Compile native DJ preview/metadata QA, without launching or controlling real players."""
from pathlib import Path
import platform
import subprocess

root = Path(__file__).resolve().parent.parent
out = root / 'build/dj-qa'
out.mkdir(parents=True, exist_ok=True)
sources = sorted(str(p) for p in (root / 'Sources/NotchDJ').rglob('*.swift') if p.name != 'DJApp.swift')
subprocess.run([
    'xcrun', 'swiftc', '-swift-version', '6', '-target', f'{platform.machine()}-apple-macosx14.0',
    '-parse-as-library', '-module-cache-path', str(out / 'module-cache'), *sources,
    str(root / 'scripts/check-dj.swift'), '-framework', 'Carbon', '-framework', 'ServiceManagement',
    '-framework', 'CoreMediaIO', '-framework', 'Network', '-o', str(out / 'DJQA'),
], check=True)
subprocess.run([str(out / 'DJQA'), str(out)], check=True)
