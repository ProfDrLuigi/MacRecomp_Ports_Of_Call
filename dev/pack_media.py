"""Reproducibly package the media shared by all three launchers."""
from pathlib import Path
from hashlib import sha256
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from concurrent.futures import ThreadPoolExecutor
import subprocess as sp
import sys
from tempfile import TemporaryDirectory
root = Path(__file__).resolve().parent
archive=root.parent/'work.zip'
src=root/'artwork'
inputs=sorted((src/'HD').rglob('*'))+[src/'Launcher.png',root/'Music/Global Routes.m4a',root/'Music/Global Horizons.m4a']
def encode(f):
    data=f.read_bytes()
    if f.suffix not in ('.jpg','.png'):return data
    with TemporaryDirectory() as temp:
        dst=Path(temp)/f.name
        if f.suffix=='.png':
            sp.run(['xcrun','--sdk','iphoneos','pngcrush','-q',f,dst],check=True,stderr=sp.DEVNULL)
        else:
            sp.run(['jpegtran','-copy','all','-optimize','-progressive','-outfile',dst,f],check=True)
        if dst.exists() and dst.stat().st_size<len(data):
            def pixels(p):
                return sha256(sp.check_output(['magick',p,'-depth','8','rgba:-'])).digest()
            if pixels(dst)==pixels(f):return dst.read_bytes()
    return data

inputs=[f for f in inputs if f.is_file() and not f.name.startswith('.')]
with ThreadPoolExecutor(5) as pool:
    contents=list(pool.map(encode,inputs))
records=[]
with ZipFile(archive,'w') as z:
    for f,data in zip(inputs,contents):
        rel=f.relative_to(root if f.suffix=='.m4a' else src).as_posix()
        z.writestr(ZipInfo(rel),data,compress_type=ZIP_DEFLATED,compresslevel=9)
        records.append(f'{sha256(data).hexdigest()} {len(data)} {rel}')
if archive.stat().st_size>=100*1024*1024:
    raise ValueError(f'Archive too large for GitHub: {archive.stat().st_size}')
digest=sha256(archive.read_bytes()).hexdigest()
(root/'media.txt').write_text('\n'.join([sys.argv[1] if len(sys.argv)>1 else 'https://raw.githubusercontent.com/ProfDrLuigi/MacRecomp_Ports_Of_Call/main/work.zip',digest,*records])+'\n')
print(len(records),archive.stat().st_size,archive.stat().st_size/1048576,digest)
