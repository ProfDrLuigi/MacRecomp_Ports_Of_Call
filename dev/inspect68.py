import struct,sys,collections,re
from pathlib import Path
import capstone
md=capstone.Cs(capstone.CS_ARCH_M68K,capstone.CS_MODE_M68K_000)
raw=(Path(__file__).resolve().parent/'build'/'PoC'/'PortsOfCall').read_bytes()
pos=0
def integer():
    global pos
    pos+=4
    return int.from_bytes(raw[pos-4:pos],"big")
assert integer()==1011 and integer()==0
count=integer()
assert integer()==0 and integer()==count-1
sizes=[(integer()&0x3fffffff)*4 for i in range(count)]
base=[0x10000,0x40000,0x50000]
hunks=[]
rel=[]
for i in range(count):
    typ=integer()
    size=integer()*4
    h=bytearray(raw[pos:pos+size]) if typ!=1003 else bytearray(size)
    if typ!=1003:pos+=size
    while (tag:=integer())!=1010:
        assert tag==1004
        while (n:=integer()):
            j=integer()
            for k in range(n):
                off=integer()
                val=int.from_bytes(h[off:off+4],'big')
                h[off:off+4]=(val+base[j]).to_bytes(4,"big")
                rel.append((i,off,j,val))
    hunks.append(h)
assert pos==len(raw)
code=hunks[0]
if __name__=="__main__":
    if len(sys.argv)>1:
        for arg in sys.argv[1:]:
            a,b=(int(v,16) for v in arg.split('-'))
            for ins in md.disasm(code[a:b],a):
                print(f"{ins.address:05x} {ins.mnemonic:9s} {ins.op_str}")
    else:
        print(sizes,list(map(len,hunks)),collections.Counter((i,j) for i,o,j,v in rel))
        print([(hex(o),hex(v)) for i,o,j,v in rel if i==0 and j==0][:50])
        print([(hex(o),hex(v)) for i,o,j,v in rel if i==1 and j==0][:50])
        print([(hex(o),hex(v)) for i,o,j,v in rel if i==0 and j==2][:30])
        print(sorted((hex(v) for i,o,j,v in rel if j==0 and v>0x1d8a4))[:80])
        print(hunks[1][:152].hex(' ',4))
