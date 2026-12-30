"""Build extra import tables from verified local disks, never their boot code."""
from base64 import b64encode
from hashlib import sha256
from pathlib import Path
from struct import pack
from zipfile import ZipFile, BadZipFile
from zlib import compress

from amiga import REQUIRED, parse_adf, read_adf

# SHA-256 of the concatenated lowercase hex digests in REQUIRED order.
# Disk names, boot sectors and personal saves do not identify an edition.
EDITIONS = {
    # The Disc Company release shares the English 1.1 executable but has a different filer.dat.
    'bcbea6f9f4e77d39c0d6878a504ab8a95be879e062de095bdeb70cd681dde4c1': '1.1 EN The Disc Company (1989)',
    '093b45bbdccba7a1e525359d3cfcf906940437a90dfa99e5a4a6332fbf245574': '1.0 EN',
    '18341fd0f122e54d7242ef655f6e8171d2200befad08b8b43f96f25acc0e576e': '1.0 EN PoC',
    'f21737fc6904d21ca568dcc2f294a65dd782baee01f87bfb11a2e7d29cc5e687': '1.0 ES',
    'ca2844e553083fc6477434cce8bda61a296b81c37e3ed190f72cb83de3093610': '1.0 DE',
}
ALIASES = ('PoC', 'PortsOfCallG')


def canonical(name):
    for stem in ALIASES:
        if name in (stem.lower(), stem.lower() + '.info'):
            return 'portsofcall' + name[len(stem):]
    return name


def read_reference(path):
    if path.suffix.lower() != '.zip':
        return read_adf(path, canonical)
    try:
        with ZipFile(path) as archive:
            entries = [e for e in archive.infolist()
                       if e.filename.lower().endswith('.adf') and e.file_size == 1760 * 512]
            if len(entries) != 1:
                raise ValueError(f'Provide one reference disk per ZIP: {path}')
            return parse_adf(archive.read(entries[0]), canonical)
    except BadZipFile as exc:
        raise ValueError(f'Invalid reference archive: {path}') from exc


def difference(source, target):
    """Align unchanged blocks, then encode source offset, length, byte differences.

    Each output byte depends on a byte from the verified disk. A shift in the
    executable or picture index should not turn a whole file into new data.
    """
    if len(source) < len(target):
        raise ValueError('Reference is shorter than the target file')
    width = 16
    unique = {}
    for pos in range(len(source) - width + 1):
        block = source[pos:pos + width]
        unique[block] = pos if block not in unique else None
    spans = {0: 0}
    shift = 0
    for pos in range(0, len(target) - width + 1, width):
        block = target[pos:pos + width]
        if source[pos + shift:pos + shift + width] == block:
            continue
        at = unique.get(block)
        if at is not None:
            shift = at - pos
            spans[pos] = at

    delta = bytearray()
    for (pos, at), end in zip(spans.items(), [*spans, len(target)][1:]):
        length = end - pos
        at = min(at, len(source) - length)
        delta.extend(pack('>II', at, length))
        delta.extend((b - a) & 255 for a, b in zip(source[at:at + length], target[pos:end]))
    return len(delta), b64encode(compress(delta, 9)).decode('ascii')


def import_tables(paths, baseline):
    profiles = {}
    for path in paths:
        files = read_reference(path)
        if any(name.lower() not in files for name in REQUIRED):
            raise ValueError(f'Incomplete import reference: {path}')
        hashes = [sha256(files[name.lower()]).hexdigest() for name in REQUIRED]
        fingerprint = sha256(''.join(hashes).encode('ascii')).hexdigest()
        if fingerprint not in EDITIONS:
            raise ValueError(f'Unknown import reference: {path}')
        profiles[fingerprint] = (files, hashes)

    aliases = ', '.join(f'@"{name}"' for name in ALIASES)
    rows = ['static NSArray *programAliases(void) { return @[' + aliases + ']; }']
    changes = {}
    # A null pointer means this file already has the required 1.1 digest.
    sets = ['    {NULL},  // English 1.1']
    for fingerprint, (files, hashes) in sorted(profiles.items()):
        entries = []
        for name, digest in zip(REQUIRED, hashes):
            if digest == REQUIRED[name]:
                entries.append('NULL')
                continue
            if digest not in changes:
                size, encoded = difference(files[name.lower()], baseline[Path(name).name])
                symbol = f'change{len(changes)}'
                rows.append(f'static const ImportDelta {symbol} = {{"{digest}", {size}, "{encoded}"}};')
                changes[digest] = symbol
            entries.append('&' + changes[digest])
        sets.append('    {' + ', '.join(entries) + '},  // ' + EDITIONS[fingerprint])
    print('Wrapper import: 1.1 EN', *(EDITIONS[p] for p in sorted(profiles)), sep=', ')
    return rows + ['static const ImportDelta *const editions[][RequiredCount] = {', *sets, '};']
