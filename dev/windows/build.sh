#!/bin/bash
# Cross-build on macOS with MinGW-w64 and the installed .NET Framework compiler.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B portable/prepare.py
mkdir -p build/win64/obj
printf '%s\n' build/gen/*.c bitmap.c | xargs -P 6 -I {} sh -c '
    src="$1"
    out="build/win64/obj/$(basename "$src" .c).o"
    if [ ! -f "$out" ] || [ "$src" -nt "$out" ] || [ core.h -nt "$out" ] || [ build/gen/pages.h -nt "$out" ]; then
        x86_64-w64-mingw32-gcc -std=gnu11 -O2 -c "$src" -o "$out"
    fi
' poccompile {}
mkdir -p build/win64/app
x86_64-w64-mingw32-gcc -std=gnu11 -O2 -static -shared -s -Ibuild/portable -include portable/compat.h os.c graphics.c classic.c language.c scene.c portable/engine.c portable/disk.c windows/sound.c windows/PortsCore.def build/win64/obj/*.o -ladvapi32 -lwinmm -o build/win64/app/PortsCore.dll
x86_64-w64-mingw32-objdump -p build/win64/app/PortsCore.dll | grep 'DLL Name'
mkdir -p build/win64/app/Resources
cp build/portable/{media.txt,index.html,labels.tsv,disks.bin} build/win64/app/Resources/
sips -s format ico -Z 256 artwork/AppIcon.icns --out build/win64/Ports.ico >/dev/null
export MTL_HUD_ENABLED=1 MTL_HUD_ELEMENTS=fps
runInIDE() {
  /Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine --bottle IDE --workdir "$PWD" "$@"
}
runInIDE 'C:\windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe' /nologo /target:winexe /codepage:65001 /optimize+ /platform:x64 /win32icon:build/win64/Ports.ico /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll '/out:build/win64/app/Ports of Call.exe' windows/Core.cs windows/Launcher.cs windows/Play.cs windows/Hd.cs
# Explicit list prevents any local diagnostics or test data entering the package.
cd build/win64/app
/usr/bin/zip -q -X -FS ../Ports-of-Call-Windows-x64.zip "Ports of Call.exe" PortsCore.dll Resources/{media.txt,index.html,labels.tsv,disks.bin}
