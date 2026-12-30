"""Build the Android native libraries, including 16 KiB page support."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import os,subprocess,sys
api=int(sys.argv[1])
root=Path(__file__).resolve().parents[1]
sdk=Path(os.environ.get("ANDROID_HOME",Path.home()/"Library/Android/sdk"))
tools=next((sdk/'ndk/28.2.13676358/toolchains/llvm/prebuilt').glob('*/bin'))
src=[*sorted((root/'build/gen').glob('*.c')),*[root/f'{x}.c' for x in ('bitmap','os','graphics','scene','classic','language','portable/engine','portable/disk','android/jni')]]
for abi,triple in (('arm64-v8a','aarch64'),('x86_64','x86_64')):
    out=root/'build/android/obj'/f'api{api}'/abi
    out.mkdir(exist_ok=True,parents=True)
    lib=root/'build/android/jni'/abi
    lib.mkdir(exist_ok=True,parents=True)
    cc=tools/f'{triple}-linux-android{api}-clang'
    headers=[*root.glob('*.h'),root/'build/portable/hashes.h',root/'build/gen/pages.h']
    def build(s):
        o=out/(s.stem+'.o')
        if not o.exists() or any(p.stat().st_mtime>o.stat().st_mtime for p in (s,*headers,*([root/'portable/hd.h',root/'build/portable/props.h',root/'build/portable/hazards.h',root/'build/portable/routes.h'] if s.stem=='engine' else []))):
            subprocess.run([cc,'-c','-std=gnu11','-O2','-fPIC','-fvisibility=hidden','-I'+str(root/'build/portable'),s,'-o',o],check=True)
        return o
    with ThreadPoolExecutor(max_workers=6) as pool:
        objs=list(pool.map(build,src))
    subprocess.run([cc,'-shared','-s','-Wl,-z,max-page-size=16384','-Wl,--no-undefined',*objs,'-lm','-o',lib/'libports.so'],check=True)
    print(abi,'ready',flush=True)
