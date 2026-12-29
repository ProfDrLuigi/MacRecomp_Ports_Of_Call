"""Run in a Mac GUI session with Metal. No personal saves are read."""
import os
from pathlib import Path
import subprocess

app = Path(__file__).resolve().parent / 'build/Ports of Call.app'
exe = app / 'Contents/MacOS/PortsOfCall'
subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)
for cpu in ('arm64', 'x86_64'):
    subprocess.run(['lipo', '-verify_arch', cpu, exe], check=True)
for options in ([], ['--compat'], ['--classic', '--en', '--compat']):
    result = subprocess.run([exe, '--smoke', *options], env=dict(os.environ, MTL_HUD_ENABLED='1'),
                            text=True, capture_output=True, timeout=70)
    if result.returncode or 'Metal: 610 frames.' not in result.stderr:
        raise SystemExit(result.stderr[-2000:] or 'Smoke test failed')
    print(options, next(s for s in result.stderr.splitlines() if s.startswith('Metal: 610 frames.')))
