import struct,sys,collections,json,hashlib
from pathlib import Path
from capstone import *
from capstone.m68k import *
from inspect68 import code, base, hunks, sizes, rel, re
t=sys.modules[__name__]
ROOT=Path(__file__).resolve().parent/'build'
D=Cs(CS_ARCH_M68K,CS_MODE_BIG_ENDIAN|CS_MODE_M68K_000);D.detail=True
CURRENT=None
COND={'t':0,'f':1,'hi':2,'ls':3,'cc':4,'cs':5,'ne':6,'eq':7,'vc':8,'vs':9,'pl':10,'mi':11,'ge':12,'lt':13,'gt':14,'le':15,'ra':1}
def reg(n):
 name=D.reg_name(n)
 if name and name[0] in 'da' and name[1:].isdigit():return int(name[1:])+(8 if name[0]=='a' else 0)
 return None
def extension_size(o):
    am = o.address_mode
    if o.type == M68K_OP_IMM:
        op = CURRENT.mnemonic.split('.')[0]
        if op in ('moveq','addq','subq','lsl','lsr','asl','asr','rol','ror','roxl','roxr','trap'): return 0
        return 4 if CURRENT.op_size.size == 4 and op not in ('btst','bset','bclr','bchg') else 2
    if am == M68K_AM_ABSOLUTE_DATA_LONG: return 4
    if am in (M68K_AM_ABSOLUTE_DATA_SHORT,M68K_AM_REGI_ADDR_DISP,M68K_AM_AREGI_INDEX_8_BIT_DISP,M68K_AM_AREGI_INDEX_BASE_DISP,M68K_AM_PCI_DISP,M68K_AM_PCI_INDEX_8_BIT_DISP,M68K_AM_PCI_INDEX_BASE_DISP): return 2
    return 0

def operand(o,a,index=0,size=4):
    am=o.address_mode;ext=a+2+sum(t.extension_size(p) for p in t.CURRENT.operands[:index])
    if t.CURRENT.mnemonic.startswith('movem'):ext+=2
    if o.type==M68K_OP_REG and am not in (M68K_AM_REGI_ADDR,M68K_AM_REGI_ADDR_POST_INC,M68K_AM_REGI_ADDR_PRE_DEC):
        r=t.reg(o.reg);return f'reg_addr({r})' if r is not None else '(Address){3,0,0}'
    if o.type==M68K_OP_IMM:
        length=t.extension_size(o)
        return f'immediate({"longword" if length==4 else "word"}(m,{ext}))' if length else f'immediate({o.imm&0xffffffff}u)'
    if am in (M68K_AM_ABSOLUTE_DATA_SHORT,M68K_AM_ABSOLUTE_DATA_LONG):
        return f'memory(longword(m,{ext}))' if am==M68K_AM_ABSOLUTE_DATA_LONG else f'memory((uint32_t)sign(word(m,{ext}),2))'
    if am==M68K_AM_PCI_DISP:return f'memory({ext}+(int64_t)sign(word(m,{ext}),2))'
    if am in (M68K_AM_REGI_ADDR,M68K_AM_REGI_ADDR_POST_INC,M68K_AM_REGI_ADDR_PRE_DEC):
        fn={3:'indirect',4:'post',5:'pre'}[am];return f'{fn}(m,{t.reg(o.reg)}'+(f',{size})' if am in (4,5) else ')')
    if am==M68K_AM_REGI_ADDR_DISP:return f'offset(m,{t.reg(o.mem.base_reg)},sign(word(m,{ext}),2))'
    if am in (M68K_AM_AREGI_INDEX_8_BIT_DISP,M68K_AM_AREGI_INDEX_BASE_DISP,M68K_AM_PCI_INDEX_8_BIT_DISP,M68K_AM_PCI_INDEX_BASE_DISP):
        base=str(t.reg(o.mem.base_reg)) if am in (7,8) else '-1';idx=t.reg(o.mem.index_reg)
        if idx is None or base=='None':raise ValueError('Not a 68000 indexed address')
        disp=o.mem.disp+(a+2 if am in (12,13) else 0)
        return f'indexed(m,{base},{idx},{str(bool(o.mem.index_size)).lower()},{disp})'
    raise ValueError(f'Unsupported EA {am}: {o.type}')

def instruction(i):
    t.CURRENT=i;a=i.address;op=i.mnemonic.split('.')[0];size=i.op_size.size or 4;ops=i.operands;nxt=a+i.size
    def ea(j,s=None):return operand(ops[j],a,j,s or size)
    def res(j,s=None):return f'Address e{j}={ea(j,s)}'
    def get(j,s=None):return f'get(m,e{j},{s or size})'
    def put(j,value,s=None):return f'put(m,e{j},{value},{s or size})'
    def standard():return [res(0),f'uint32_t source={get(0)}',res(1),f'uint32_t destination={get(1)}','(void)source','(void)destination']
    def jump():return f'({a+2}+(int64_t)sign({"word" if i.size==4 or op.startswith("db") else "byte"}(m,{a+2 if i.size==4 or op.startswith("db") else a+1}),{2 if i.size==4 or op.startswith("db") else 1}))'
    code=[]
    if op=='moveq':
        r=t.reg(ops[1].reg);code=[f'm->r[{r}]=(uint32_t)sign(byte(m,{a+1}),1)',f'logic(m,m->r[{r}],4)']
    elif op=='move':
        code=[res(0),f'uint32_t value={get(0)}',res(1),put(1,'value')]
        if t.reg(ops[1].reg) is not None or ops[1].type!=M68K_OP_REG:code+=[f'logic(m,value,{size})']
    elif op=='movea':code=[res(0),f'm->r[{t.reg(ops[1].reg)}]=(uint32_t)sign({get(0)},{size})']
    elif op=='lea':code=[res(0),f'm->r[{t.reg(ops[1].reg)}]=(uint32_t)e0.address']
    elif op in ('add','addi','addq','sub','subi','subq','cmp','cmpi','cmpa','cmpm','adda','suba','addx','subx'):
        code=standard();rr=t.reg(ops[1].reg)
        if op in ('adda','suba','cmpa'):
            source=f'(uint32_t)sign(source,{size})' if size==2 else 'source'
            code += [f'(void)subtract(m,m->r[{rr}],{source},4,true,false)'] if op=='cmpa' else [f'm->r[{rr}]{"+" if op=="adda" else "-"}={source}']
        elif op in ('addq','subq') and ops[1].address_mode==2:code += [f'm->r[{rr}]{"+" if op=="addq" else "-"}=source']
        else:
            fn='add' if op.startswith('add') else 'subtract';flags=(','+str(op.startswith('cmp')).lower()) if fn=='subtract' else ''
            code += [f'uint32_t value={fn}(m,destination,source,{size}{flags},{str(op.endswith("x")).lower()})']
            code += ['(void)value'] if op.startswith('cmp') else [put(1,'value')]
    elif op in ('and','andi','or','ori','eor','eori'):
        code=standard();sym='&' if op.startswith('and') else '^' if op.startswith('eor') else '|'
        code += [f'uint32_t value=destination{sym}source',put(1,'value')]
        if t.reg(ops[1].reg) is not None or ops[1].type!=M68K_OP_REG:code += [f'logic(m,value,{size})']
    elif op in ('clr','tst','not','neg','negx'):
        code=[res(0)]
        if op=='clr':code += [put(0,'0'),f'logic(m,0,{size})']
        elif op=='tst':code += [f'logic(m,{get(0)},{size})']
        elif op=='not':code += [f'uint32_t value=~{get(0)}',put(0,'value'),f'logic(m,value,{size})']
        else:code += [f'uint32_t value=subtract(m,0,{get(0)},{size},false,{str(op=="negx").lower()})',put(0,'value')]
    elif op=='tas':
        code=[res(0,1),f'uint32_t value={get(0,1)}','logic(m,value,1)',put(0,'value|128u',1)]
    elif op in ('btst','bset','bclr','bchg'):
        width=4 if ops[1].type==M68K_OP_REG else 1
        code=[res(0,4),f'uint32_t bit=get(m,e0,4)%{width*8}',res(1,width),f'uint32_t value=get(m,e1,{width})','uint32_t flag=1u<<bit','m->z=(value&flag)==0']
        if op!='btst':code += [put(1,{'bset':'value|flag','bclr':'value&~flag','bchg':'value^flag'}[op],width)]
    elif op in ('lsl','lsr','asl','asr','ror','rol','roxl','roxr'):
        kind={'asr':0,'asl':1,'lsr':2,'lsl':3,'roxr':4,'roxl':5,'ror':6,'rol':7}[op]
        code=[res(0),f'uint32_t value=shift(m,{get(0)},1,{size},{kind})',put(0,'value')] if len(ops)==1 else [res(0,4),'uint32_t count=get(m,e0,4)',res(1),f'uint32_t value=shift(m,{get(1)},count,{size},{kind})',put(1,'value')]
    elif op in ('mulu','muls','divu','divs'):
        rr=t.reg(ops[1].reg);code=[res(0,2),'uint32_t source=get(m,e0,2)']
        if op=='mulu':code += [f'm->r[{rr}]=(m->r[{rr}]&65535u)*source',f'logic(m,m->r[{rr}],4)']
        elif op=='muls':code += [f'm->r[{rr}]=(uint32_t)(sign(m->r[{rr}],2)*sign(source,2))',f'logic(m,m->r[{rr}],4)']
        else:code += [f'divide(m,{rr},source,{str(op=="divs").lower()})']
    elif op=='swap':
        rr=t.reg(ops[0].reg);code=[f'm->r[{rr}]=m->r[{rr}]<<16|m->r[{rr}]>>16',f'logic(m,m->r[{rr}],4)']
    elif op=='ext':
        rr=t.reg(ops[0].reg);code=[f'setRegister(m,{rr},(uint32_t)sign(m->r[{rr}],{1 if size==2 else 2}),{size})',f'logic(m,m->r[{rr}],{size})']
    elif op=='exg':
        r0,r1=t.reg(ops[0].reg),t.reg(ops[1].reg);code=[f'uint32_t value=m->r[{r0}]',f'm->r[{r0}]=m->r[{r1}]',f'm->r[{r1}]=value']
    elif op=='movem':
        load=ops[0].type!=M68K_OP_REG_BITS;mo=ops[0] if load else ops[1];rm=ops[1] if load else ops[0];am=mo.address_mode;rr=t.reg(mo.reg) if am in (3,4,5) else -1
        addr=f'm->r[{rr}]' if am in (4,5) else f'({operand(mo,a,0 if load else 1,size)}).address'
        code=[f'moveMultiple(m,{rm.register_bits},{addr},{size},{str(load).lower()},{rr},{str(am==5).lower()},{str(am==4).lower()})']
    elif op=='movep':
        load=ops[0].type!=M68K_OP_REG;mo=ops[0] if load else ops[1];rr=t.reg(ops[1].reg if load else ops[0].reg)
        code=[f'int64_t address=({operand(mo,a,0,size)}).address']
        if load:code += ['uint32_t value=0',f'for(int j=0;j<{size};j++){{value=value<<8|byte(m,address+j*2);}}',f'setRegister(m,{rr},value,{size})']
        else:code += [f'for(int j=0;j<{size};j++){{putByte(m,address+j*2,m->r[{rr}]>>(({size}-1-j)*8));}}']
    elif op in ('jmp','jsr','pea'):
        code=[res(0,4)]
        if op in ('jsr','pea'):code += [f'push(m,{nxt})' if op=='jsr' else 'push(m,(uint32_t)e0.address)']
        if op!='pea':code += ['m->pc=e0.address']
    elif op in ('bra','bsr'):
        if op=='bsr':code += [f'push(m,{nxt})']
        code += [f'm->pc={jump()}']
    elif op.startswith('b') and op[1:] in t.COND:code=[f'if(condition(m,{t.COND[op[1:]]})){{m->pc={jump()};}}']
    elif op.startswith('db') and op[2:] in t.COND:
        rr=t.reg(ops[0].reg);code=[f'if(!condition(m,{t.COND[op[2:]]})){{setRegister(m,{rr},m->r[{rr}]-1u,2);if((m->r[{rr}]&65535u)!=65535u){{m->pc={jump()};}}}}']
    elif op.startswith('s') and op[1:] in t.COND and len(ops)==1:code=[res(0,1),put(0,f'condition(m,{t.COND[op[1:]]})?255:0',1)]
    elif op=='rts':code=['m->pc=pop(m)']
    elif op=='rte':code=['returnInterrupt(m)']
    elif op=='link':
        rr=t.reg(ops[0].reg);v=ops[1].imm&65535;v=v if v<32768 else v-65536
        code=[f'push(m,m->r[{rr}])',f'm->r[{rr}]=m->r[15]',f'm->r[15]+={v&0xffffffff}u']
    elif op=='unlk':
        rr=t.reg(ops[0].reg);code=[f'm->r[15]=m->r[{rr}]',f'm->r[{rr}]=pop(m)']
    elif op=='nop':pass
    else:raise ValueError(f'Unsupported {op}')
    return '{'+f'm->pc={nxt};'+';'.join(code)+';break;}'


def walk():
    # The Aztec C code uses a table of absolute JMPs in the data hunk.
    # Indirect switch destinations are relative to the indexed JMP's extension word.
    pending=[0]+[v for i,o,j,v in rel if i==1 and j==0 and o<0x37e]
    for match in re.finditer(rb'\xb0\xbc....\x64\x0a\xe3\x80\x30\x3b..\x4e\xfb\x00\x00',code):
        a=match.start()
        count=int.from_bytes(code[a+2:a+6],"big")
        table=a+12+int.from_bytes(code[a+13:a+14],"big",signed=True)
        for offset, in struct.iter_unpack('>h',code[table:table+2*count]):
            pending.append(a+16+offset)
    pending.extend([0x1e5a0,0x1eaa0,0x1dc14])
    pending.extend(p.start() for p in re.finditer(rb'\x4e\x55',code) if p.start()%2==0 and p.start()>=0x832)
    found={}
    while pending:
        a=pending.pop()
        if a in found or a<0 or a>=len(code) or a%2:continue
        i=next(D.disasm(bytes(code[a:a+24]),base[0]+a,count=1),None)
        if i is None:continue
        found[a]=i
        op=i.mnemonic.split('.')[0]
        if op in ['rts','rte','dc','illegal']:continue
        if op in ['jmp','jsr'] and i.operands[0].address_mode in [M68K_AM_PCI_DISP,M68K_AM_ABSOLUTE_DATA_LONG]:
            pending.append(int(i.op_str.split('.')[0].split('(')[0][1:],16)-base[0])
        if op in ('bra','bsr') or (op.startswith('b') and op[1:] in COND) or op.startswith('db'):
            pending.append(int(i.op_str.split('$')[-1],16)-base[0])
        if op in ('pea','lea') and '(pc)' in i.op_str and a>=0x1d8a4:
            dest=int(i.op_str.split('(')[0][1:],16)-base[0]
            if code[dest:dest+2] in [b'\x4e\x55',b'\x2f\x0d',b'\x20\x6f',b'\x4c\xef']:pending.append(dest)
        if op not in ('jmp','bra'):pending.append(a+i.size)
    return found
def build():
    found=walk()
    pages=collections.defaultdict(list)
    errors=[]
    for a,i in sorted(found.items()):
        try: body=instruction(i)
        except Exception as e:
            errors.append((hex(a),i.mnemonic,i.op_str,str(e)))
            body='{fail(m,"Unsupported original instruction");break;}'
        pages[i.address>>8].append(f'case 0x{i.address:x}: {body}')
    out=ROOT/'gen'
    out.mkdir(exist_ok=True)
    keys=sorted(pages)
    groups=[keys[p:p+24] for p in range(0,len(keys),24)]
    (out/'pages.h').write_text(''.join(f'void page_{p:x}(Machine *m);\n' for p in keys))
    for ix,group in enumerate(groups):
        text='#include "../../core.h"\n'
        for p in group:
            text+=f'void page_{p:x}(Machine *m){{switch(m->pc){{\n'+'\n'.join(pages[p])+'\ndefault:fail(m,"Unknown code address");}}\n'
        (out/f'page{ix:02}.c').write_text(text)
    (out/'dispatch.c').write_text('#include "../../core.h"\n#include "pages.h"\nvoid step(Machine *m){switch(m->pc>>8){\n'+''.join(f'case 0x{p:x}:page_{p:x}(m);break;\n' for p in keys)+'default:fail(m,"Missing code page");}}\n')
    (out/'listing.txt').write_text(''.join(f'{a:05x} {i.mnemonic:10} {i.op_str}\n' for a,i in sorted(found.items())))
    (ROOT/'memory.bin').write_bytes(code+bytes(base[1]-base[0]-len(code))+hunks[1])
    if errors: raise RuntimeError(errors[:10])
    print(len(found), 'instructions in',len(pages),'pages')
    print(collections.Counter(i.mnemonic for i in found.values()).most_common(10))
    print("indirect",[(hex(a),i.op_str) for a,i in found.items() if i.mnemonic in ('jsr','jmp') and not i.op_str.startswith('$') and '(a4)' not in i.op_str and '(a6)' not in i.op_str][:50])
if __name__=='__main__':build()
