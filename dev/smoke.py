"""Exercise the local build or the standalone wrapper from a graphical session."""
import argparse
import json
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


def check_manual():
    # Verify the packaged reader, including the images available before disk import.
    lines = (app / 'Contents/Resources/Manual/index.html').read_text().splitlines()

    def embedded(key):
        prefix = f'const {key}='
        return json.loads(next(line[len(prefix):-1] for line in lines if line.startswith(prefix)))

    chapters, scans, views = map(embedded, ('chapters', 'scans', 'views'))
    assert len(chapters) == 14 and len(scans) == 10 and len(views) == 9
    assert all(len(c['title']) == 9 and c['body'] for c in chapters)
    assert all(len(group) == 3 for group in views)
    assert all(src.startswith('data:image/') for src in scans + [v for group in views for v in group.values()])
    print('Offline manual: 14 chapters, 9 languages, 27 figures and 10 original scans.', flush=True)


def run(options, profile, source=None):
    env = dict(os.environ, MTL_HUD_ENABLED='1', POC_TEST_ROOT=str(profile), POC_TEST_INPUT=str(source or ''))
    result = subprocess.run([exe, '--smoke', *options], env=env, text=True, capture_output=True, timeout=70)
    if result.returncode or 'Metal: 610 frames.' not in result.stderr:
        raise SystemExit(result.stderr[-2000:] or 'Smoke test failed')
    print(options, next(s for s in result.stderr.splitlines() if s.startswith('Metal: 610 frames.')), flush=True)


with tempfile.TemporaryDirectory() as tmp:
    profile = Path(tmp)
    if args.wrapper:
        check_manual()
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
