#!/usr/bin/env python3
"""Compile native regression checks against production mixer code; no audio taps or defaults writes."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
output = root / 'build' / 'deck-qa'
output.mkdir(parents=True, exist_ok=True)
mixer = root / 'Sources' / 'NotchDJ' / 'Mixer' / 'AppVolumeMixer.swift'
combined = output / 'MixerDeckChecks.swift'
combined.write_text(mixer.read_text() + '\n' + (root / 'scripts' / 'check-decks.swift').read_text())
sources = sorted(str(path) for path in (root / 'Sources' / 'NotchDJ').rglob('*.swift')
                 if path.name not in {'DJApp.swift', 'AppVolumeMixer.swift'})
binary = output / 'DeckChecks'
subprocess.run(['xcrun', 'swiftc', '-swift-version', '6', '-parse-as-library',
                '-module-cache-path', str(output / 'module-cache'), *sources, str(combined),
                '-framework', 'Carbon', '-framework', 'ServiceManagement', '-framework', 'CoreMediaIO',
                '-framework', 'Network', '-o', str(binary)], check=True)
subprocess.run([str(binary)], check=True)
