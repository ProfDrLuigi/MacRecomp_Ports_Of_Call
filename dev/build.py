"""Build the macOS app with game files from a local Amiga copy."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from amiga import REQUIRED, read_game
from editions import import_tables

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / 'build'
MEMORY = '44ddc6bb208a9479b2d9397abc41c059d4760dcf1df34c2b673090a80ad3e618'
MUSIC = ('Global Routes.m4a', 'Global Horizons.m4a')
OPTIONAL = {
    'pictures-de.dat': '88920aa3f14525d338303e10a38bc7dae2e26e5f74d10829cfeef7729cb41714',
    'topaz8-header.bin': '65b0aaace450d39ed8f9e0a1c8d1ea672c7870b51a736c86eb6badc2f484e63c',
    'topaz8-locations.bin': '12592729c0dec2942d4059f6ee83a216be4bbeaf4a7795aa5b550c0200291e4a',
    'topaz8-strike.bin': '49316d45458376d6deabb5cde1ce72eec100b2406b40f26ef39e6d019acd43e1',
}


def run(*command):
    subprocess.run(command, cwd=ROOT, check=True)


def inline_image(path):
    data = path.read_bytes()
    if data.startswith(b'\xff\xd8'):
        fmt = 'jpeg'
    elif data.startswith(b'\x89PNG\r\n\x1a\n'):
        fmt = 'png'
    else:
        raise ValueError(f'Invalid manual image: {path}')
    return f'data:image/{fmt};base64,' + base64.b64encode(data).decode('ascii')


def guide(destination):
    # The reader uses the native launcher's language order and strings.
    strings = ''.join(json.loads(s) for s in (ROOT / 'Translations.inc').read_text().splitlines())
    catalog = json.loads(strings)
    guide_dir = ROOT / 'guide'
    languages = {k: catalog[k] for k in ('codes', 'names', 'ui')}
    chapters = json.loads((guide_dir / 'chapters.json').read_text())
    scans = [inline_image(guide_dir / 'scans' / f'source-{i:02d}.{"jpg" if i == 1 else "png"}')
             for i in range(1, 11)]
    # The English figures are also used in the project README.
    figures = {'1010': 'bridge.jpg', '2100': 'world-map.jpg', '4020': 'harbour.jpg'}
    views = []
    for code in languages['codes']:
        if code == 'en':
            views.append({key: inline_image(ROOT.parent / 'screenshots' / name)
                          for key, name in figures.items()})
        else:
            views.append({key: inline_image(guide_dir / code / (key + '.jpg')) for key in figures})

    if len(chapters) != 14 or len(views) != 9:
        raise ValueError('The manual requires 14 chapters in all nine launcher languages')
    for number, chapter in enumerate(chapters, 1):
        texts = [chapter['title'], *(row[1:-1] for row in chapter['body'])]
        if (not chapter['body'] or not 0 <= chapter['page'] <= len(scans) or
                any(len(t) != len(views) or not all(t) for t in texts)):
            raise ValueError(f'Incomplete manual chapter {number}')
    if {r[-1] for c in chapters for r in c['body'] if r[0] == '@'} != set(figures):
        raise ValueError('Manual illustrations do not match the chapter references')

    html = (guide_dir / 'reader.html').read_text()
    for key, data in [('CHAPTERS', chapters), ('SCANS', scans), ('VIEWS', views), ('LANGUAGES', languages)]:
        marker = '__' + key + '__'
        if html.count(marker) != 1:
            raise ValueError(f'Missing or duplicate manual template marker: {marker}')
        value = json.dumps(data, ensure_ascii=False, separators=(',', ':')).replace('</', r'<\/')
        html = html.replace(marker, value)
    destination.parent.mkdir(exist_ok=True)
    destination.write_text(html)


def add_optional(directory, dest):
    if not directory.is_dir():
        raise ValueError(f'No such extra resources directory: {directory}')
    font = [p for p in OPTIONAL if p.startswith('topaz8-')]
    if sum((directory / p).is_file() for p in font) not in (0, len(font)):
        raise ValueError('All three optional Topaz files must be supplied together')
    for key, digest in OPTIONAL.items():
        p = directory / key
        if p.is_file():
            data = p.read_bytes()
            if hashlib.sha256(data).hexdigest() != digest:
                raise ValueError(f'Unsupported resource: {key}')
            (dest / key).write_bytes(data)
    for key in ('Manual/index.html', *(f'Music/{name}' for name in MUSIC)):
        if (directory / key).is_file():
            (dest / key).parent.mkdir(exist_ok=True)
            shutil.copyfile(directory / key, dest / key)


def game_manifest(sources, files):
    rows = ['static const RequiredFile required[] = {']
    for path, digest in REQUIRED.items():
        rows.append(f'    {{"{path}", "{digest}"}},')
    rows.extend(['};', f'static NSString *const memoryDigest = @"{MEMORY}";'])
    rows.append('enum { RequiredCount = sizeof(required) / sizeof(*required) };')
    rows.extend(import_tables(sources, files))
    (BUILD / 'gamefiles.inc').write_text('\n'.join(rows) + '\n')


def build(source, extras, wrapper, import_sources):
    files = read_game(source)
    program = BUILD / 'PoC' / 'PortsOfCall'
    program.parent.mkdir(exist_ok=True, parents=True)
    program.write_bytes(files['PortsOfCall'])
    run(sys.executable, '-B', 'translate.py')
    if hashlib.sha256((BUILD / 'memory.bin').read_bytes()).hexdigest() != MEMORY:
        raise ValueError('The relocated image does not match the supported game')
    if wrapper:
        game_manifest(import_sources, files)
    del files["PortsOfCall"]
    run(sys.executable, '-B', 'universal.py', *(['--wrapper'] if wrapper else []))
    with tempfile.TemporaryDirectory(dir=BUILD) as temp:
        app = Path(temp) / 'Ports of Call.app'
        out = app / 'Contents'
        (out / 'MacOS').mkdir(parents=True)
        shutil.copyfile(ROOT / 'Info.plist', out / 'Info.plist')
        shutil.copy2(BUILD / 'PortsOfCall', out / 'MacOS' / 'PortsOfCall')
        assets = out / 'Resources'
        shutil.copytree(ROOT / 'artwork', assets, ignore=shutil.ignore_patterns('.DS_Store'))
        if not wrapper:
            for name, data in files.items():
                (assets / name).write_bytes(data)
            shutil.copyfile(BUILD / 'memory.bin', assets / 'memory.bin')
        guide(assets / 'Manual' / 'index.html')
        (assets / 'Music').mkdir()
        for name in MUSIC:
            shutil.copyfile(ROOT / 'Music' / name, assets / 'Music' / name)
        if extras:
            add_optional(extras, assets)
        for name, dialect, minimum in [('display', 'metal4.0', '26.0'), ('compat', 'macos-metal2.3', '11.0')]:
            run('xcrun', '-sdk', 'macosx', 'metal', '-std=' + dialect,
                '-mmacosx-version-min=' + minimum, ROOT / 'display.metal',
                '-o', assets / (name + '.metallib'))
        run('codesign', '--force', '--sign', '-', app)
        run('codesign', '--verify', '--deep', '--strict', app)
        final = (BUILD / 'wrapper' if wrapper else BUILD) / app.name
        final.parent.mkdir(exist_ok=True)
        if final.exists():
            if not (final / 'Contents/MacOS/PortsOfCall').is_file():
                raise ValueError(f'Unexpected directory at {final}')
            final.rename(Path(temp) / 'previous.app')
        app.rename(final)
    print('Local build:', final)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path, help='English 1.1 OFS ADF or extracted disk directory')
    parser.add_argument('--extras', type=Path, help='Optional, trusted Mac edition Resources directory')
    parser.add_argument('--wrapper', action='store_true', help='Build the release with first-run import')
    parser.add_argument('--import-sources', nargs='+', type=Path, default=[],
                        help='Local 1.0 ADF or ZIP references for additional wrapper imports')
    args = parser.parse_args()
    if args.import_sources and not args.wrapper:
        parser.error('Use --import-sources with --wrapper')
    if args.wrapper and args.extras:
        parser.error('Use --extras only for a private build')
    if not __debug__:
        parser.error('Use Python without -O so the executable parser can check its input')
    try:
        build(args.source, args.extras, args.wrapper, args.import_sources)
    except (OSError, ValueError) as error:
        parser.error(str(error))
