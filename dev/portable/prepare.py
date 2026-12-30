"""Generate the shared mobile / Windows import table and resources after a wrapper build."""
import base64, json, re, shutil, struct, sys, zlib
from pathlib import Path
root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
from amiga import REQUIRED
from build import MEMORY
b = root / 'build'
out = b / 'portable'
out.mkdir(parents=True,exist_ok=True)
src = b / 'wrapper/Ports of Call.app/Contents/Resources'
if not (b/'gen/dispatch.c').is_file() or not (src/'Manual/index.html').is_file():
    sys.exit('Run dev/build.py --wrapper with the reference disk first')
manifest = (b/'gamefiles.inc').read_text()
files = list(REQUIRED.values())+[MEMORY]
(out/'hashes.h').write_text('static const char *names[] = {' +
    ','.join(json.dumps(x.lower()) for x in REQUIRED) + '};\nstatic const unsigned char expected[][32] = {\n' +
    ',\n'.join('{' + ','.join(str(n) for n in bytes.fromhex(h)) + '}' for h in files) + '};\n')
changes = {}
for k,h,n,s in re.findall(r'ImportDelta (change\d+) = \{"(\w+)", (\d+), "([^"]+)"',manifest):
    raw = zlib.decompress(base64.b64decode(s))
    assert len(raw) == int(n)
    changes[k] = (h,raw)
profiles = re.findall(r'^    \{(&?change[^\n}]+)\},',manifest,re.M)
assert len(profiles)==manifest.count('// 1.0 ')
with (out/'disks.bin').open('wb') as binary:
    binary.write(bytes([len(profiles)]))
    for row in profiles:
        ids = row.replace('&','').split(', ')
        assert len(ids)==len(REQUIRED)
        for i,k in enumerate(ids):
            h,raw = changes.get(k,(files[i],b''))
            binary.write(bytes.fromhex(h)+struct.pack('>I',len(raw))+raw)
catalog = json.loads(''.join(json.loads(s) for s in (root/'Translations.inc').read_text().splitlines()))
with (out/'labels.tsv').open('w',encoding='utf-8') as f:
    for key in ('codes','names'):
        print(key,*catalog[key],sep='\t',file=f)
    for group in ('ui','game'):
        for k,values in catalog[group].items():
            print(group,k,*values,sep='\t',file=f)
for name in ['Manual/index.html','media.txt']:
    dst=out/Path(name).name
    shutil.copyfile(root/'media.txt' if name=='media.txt' else src/name,dst)
print('Prepared',len(profiles)+1,'editions and',len(catalog['codes']),'languages')
# Reuse the Mac map registrations and projection without any Cocoa dependencies.
hd=(root/'HDView.m').read_text()
def section(start,end):
    off=hd.index(start)
    return hd[off:hd.index(end,off)+len(end)]
geo=section("static const CGPoint ports[]=", "\n};")+"\n"+section("enum { MaxPassage=", "} Passage;")+"\n"+section("static CGPoint atlasPoint(", "return result;\n}")
(out/'routes.h').write_text(geo)
docks=section("        int kind=Container,turns=0;", "if(kind!=Crane&&h>w)turns=1;")
(out/'props.h').write_text(docks)

# Share the native contour and relief functions with MinGW and Android clang.
# Four lanes and scalar component access work in both compilers.
relief=(root/'SeaHazards.h').read_text().split('// Build once per collision layout.')[0]
relief=relief.replace('ext_vector_type(3)','vector_size(16)').replace('sea.y','sea[1]').replace('sea.x','sea[0]')
relief=relief.replace('ReliefScale=6','ReliefScale=4')
(out/'hazards.h').write_text(relief)
