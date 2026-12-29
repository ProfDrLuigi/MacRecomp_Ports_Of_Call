"""Exercise the local build or the standalone wrapper from a graphical session."""
import argparse
from pathlib import Path
import os
import subprocess
import tempfile
import zipfile

from amiga import REQUIRED

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--wrapper', type=Path, help='Use this ADF to test a clean first launch')
args = parser.parse_args()
build = Path(__file__).resolve().parent / 'build'
app = (build / 'wrapper' if args.wrapper else build) / 'Ports of Call.app'
exe = app / 'Contents/MacOS/PortsOfCall'
subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)
for cpu in ('arm64', 'x86_64'):
    subprocess.run(['lipo', '-verify_arch', cpu, exe], check=True)


def run(options, profile, source=None):
    env = dict(os.environ, MTL_HUD_ENABLED='1', POC_TEST_ROOT=str(profile), POC_TEST_INPUT=str(source or ''))
    result = subprocess.run([exe, '--smoke', *options], env=env, text=True, capture_output=True, timeout=70)
    if result.returncode or 'Metal: 610 frames.' not in result.stderr:
        raise SystemExit(result.stderr[-2000:] or 'Smoke test failed')
    print(options, next(s for s in result.stderr.splitlines() if s.startswith('Metal: 610 frames.')), flush=True)


with tempfile.TemporaryDirectory() as tmp:
    profile = Path(tmp)
    if args.wrapper:
        archive = profile / 'test.zip'
        with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED) as z:
            z.writestr('other.adf', bytes(901120))
            z.write(args.wrapper, 'Disk/Ports of Call.ADF')
        folder = profile / 'Ports of Call'
        save = folder / 'Games' / 'existing.trp'
        save.parent.mkdir(parents=True)
        save.write_bytes(b'keep this save')
        run([], folder, archive)
        names = ['memory.bin'] + [Path(path).name for path in REQUIRED if path != 'PortsOfCall']
        imported = {name: (folder / name).read_bytes() for name in names}
        assert not (folder / 'Amiga-1.1').exists()
        archive.unlink()
        run(['--compat'], folder)
        second = profile / 'second'
        run(['--classic', '--en', '--compat'], second, args.wrapper.resolve())
        assert all((second / name).read_bytes() == data for name, data in imported.items())
        legacy = folder / 'Amiga-1.1'
        legacy.mkdir()
        for name in names:
            (folder / name).rename(legacy / name)
        run([], folder)
        assert all((folder / name).read_bytes() == (legacy / name).read_bytes() == data
                   for name, data in imported.items())
        assert save.read_bytes() == b'keep this save'
        print('ZIP, ADF, offline restart, migration and save preservation passed.')
    else:
        for options in ([], ['--compat'], ['--classic', '--en', '--compat']):
            run(options, profile)
