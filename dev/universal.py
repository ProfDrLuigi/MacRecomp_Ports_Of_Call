from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import subprocess, sys
root = Path(__file__).resolve().parent
archs = ('arm64', 'x86_64')
flags = ['-mmacosx-version-min=11.0', '-O2', '-Werror=unguarded-availability']
frameworks = ['Cocoa', 'Metal', 'QuartzCore', 'AVFoundation', 'GameController', 'CoreText', 'ImageIO', 'WebKit']
pages = sorted((root/'build/gen').glob('page*.c')) + [root/'build/gen/dispatch.c', root/'bitmap.c']
sources = ['App.m','Localization.m','Autosave.m','Soundtrack.m','Display.m','HDView.m','os.c','scene.c','graphics.c','classic.c','language.c']
def run(args):
    subprocess.run(args, check=True, cwd=root)
def compile_page(arch, src):
    obj = root/'build'/arch/(src.stem+'.o')
    if not obj.exists() or any(p.stat().st_mtime > obj.stat().st_mtime for p in (src,root/'game.h',root/'core.h',root/'build/gen/pages.h',root/'os.h',root/'scene.h')):
        run(['clang','-arch',arch,*flags,'-c',src,'-o',obj])
    return obj
def build(arch, test):
    with ThreadPoolExecutor(max_workers=5) as pool:
        objects = list(pool.map(lambda page:compile_page(arch,page), pages))
    exe = root/'build'/arch/('Tests' if test else 'PortsOfCall')
    opts = ['-DTEST_SHUTDOWN'] if test else []
    if '--wrapper' in sys.argv:
        opts += ['-DPOC_WRAPPER', 'GameImport.m', '-lz']
    run(['clang','-arch',arch,*flags,*opts,'-fobjc-arc','-o',exe,*sources,*objects,
         *[option for fw in frameworks for option in ('-framework',fw)]])
    return exe
if __name__ == '__main__':
    for arch in archs: (root/'build'/arch).mkdir(parents=True,exist_ok=True)
    test = '--test' in sys.argv
    if '--pages' in sys.argv:
        with ThreadPoolExecutor(max_workers=6) as pool:
            list(pool.map(lambda pair:compile_page(*pair), [(arch,src) for arch in archs for src in pages]))
    else:
        exe = root/'build'/('Tests' if test else 'PortsOfCall')
        run(['lipo','-create',*(build(arch,test) for arch in archs),'-output',exe])
        for arch in archs:
            run(['lipo','-verify_arch',arch,exe])
