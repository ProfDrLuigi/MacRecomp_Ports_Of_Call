"""Read the supported Amiga OFS disk without mounting it or writing disk paths."""
from hashlib import sha256
from pathlib import Path
from struct import unpack

# Verify the program before processing any instructions. The executable and
# resources are read from the user's local copy and never tracked in Git.
REQUIRED = {
    'PortsOfCall': '8ad78c1fa495bcb35f70d322eccaf59163e0294a885f32ecabb4b1238622f4f3',
    'PortsOfCall.info': '39909ebb12f547dfec2fc4cda3d9a651f3425b0d7e01880c3b993c03812f1b7d',
    'pictures.dat': 'c376ba51852080a45853aad5538c25185d2564025ae6e83daa958b7b64b85cca',
    'sounds.dat': 'f9b9852c8bccc3bf32c7a0185b05cdf7c9cbcbf5374ef5b1f6617dee82b9e839',
    'filer.dat': '550f738500b0205f64430bc47615bbcc0689e8ca0ef5288875738b0d7b99882e',
    'route.dat': '8ea3227b3170c56bbd7ca003e032fc8b30a1daf50200b50285527c7c581cb982',
    'fonts/rdk1/7b': '472a4a9d869474aaefd318819e9aa8aec4f2263db232ed347ea0d3cd65907b92',
    'fonts/rdk1/8': '09f22ea151644aa6faec27ce2e44ead1fc54cef4d6f192df1e0dccd8b85f6c72',
    'fonts/rdk1/13': 'e671fb64dbb19d23c9b4f5b965a38c556a291d88d67d21447bab95c4f3077cfd',
}


def read_adf(path, canonical=None):
    if path.stat().st_size != 1760 * 512:
        raise ValueError('Expected an 880 KiB Amiga ADF or an extracted directory')
    return parse_adf(path.read_bytes(), canonical)


def parse_adf(disk, canonical=None):
    if len(disk) != 1760 * 512:
        raise ValueError('Incorrect ADF length')
    if not disk.startswith(b'DOS\0'):
        raise ValueError('Expected an Amiga OFS disk')
    seen = set()
    files = {}

    def block(index):
        if not 2 <= index < 1760 or index in seen:
            raise ValueError(f'Invalid or repeated disk sector {index}')
        seen.add(index)
        b = disk[index * 512:(index + 1) * 512]
        words = unpack('>128I', b)
        if sum(words) & 0xffffffff:
            raise ValueError(f'Bad OFS checksum at sector {index}')
        return words, b

    def directory(entries, prefix):
        for index in entries[6:78]:
            while index:
                w, raw = block(index)
                name = raw[433:433 + raw[432]].decode('latin1').lower()
                if not name or '/' in name or name in ('.', '..'):
                    raise ValueError('Invalid OFS name')
                key = prefix + name
                if canonical:
                    key = canonical(key)
                if w[-1] == 2 and key in ('fonts', 'fonts/rdk1'):
                    directory(w, key + '/')
                elif w[-1] == 0xfffffffd and key in wanted:
                    if key in files:
                        raise ValueError(f'Duplicate file {key}')
                    buf = bytearray()
                    part = w[4]
                    while part:
                        h, data = block(part)
                        if h[0] != 8 or h[1] != index or h[3] > 488:
                            raise ValueError(f'Bad file block for {key}')
                        buf.extend(data[24:24 + h[3]])
                        part = h[4]
                    if len(buf) != w[81]:
                        raise ValueError(f'Incorrect length for {key}')
                    files[key] = bytes(buf)
                index = w[-4]

    wanted = {name.lower() for name in REQUIRED}
    directory(block(880)[0], '')
    return files


def read_game(path):
    if path.is_dir():
        files = {name.lower(): (path / name).read_bytes() for name in REQUIRED}
    else:
        files = read_adf(path)
    result = {}
    for name, digest in REQUIRED.items():
        data = files.get(name.lower())
        if not data or sha256(data).hexdigest() != digest:
            raise ValueError(f'Missing or unsupported {name}. Expected the English Amiga 1.1 edition.')
        result[Path(name).name] = data
    return result
