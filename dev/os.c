#include "scene.h"
#include <errno.h>
#include <unistd.h>
#include <stdarg.h>

static void logCall(Game *g, const char *format,...) {
    if (!g->trace) return;
    va_list ap;
    va_start(ap,format);
    vfprintf(stderr,format,ap);
    va_end(ap);
}
static size_t readFile(Game *g,const char *name,uint32_t addr,size_t limit) {
    char path[PATH_MAX];
    snprintf(path,sizeof(path),"%s/%s",g->resource,name);
    FILE *f=fopen(path,"rb");
    if (!f) { fail(&g->cpu,path); return 0; }
    size_t n=fread(g->cpu.ram+addr,1,limit,f);
    fclose(f);
    return n;
}
static void font(Game *g,const char *name,uint32_t addr) {
    Machine *m=&g->cpu;
    if (!readFile(g,name,addr-0x5a,4096)) return;
    for (int i=0;i<4;i++) {
        unsigned offset=addr+34+4*i+(i?2:0);
        uint32_t v=L(offset);
        if (v) WL(offset,addr-0x3a+v);
    }
}
void initGame(Game *g,const char *resource,const char *save) {
    memset(g,0,sizeof(*g));
    Machine *m=&g->cpu;
    m->ram=calloc(1,RAM_SIZE);
    g->scene=calloc(1,sizeof(Scene));
    if (!m->ram) {fail(m,"Speicherfehler");return;}
    snprintf(g->resource,sizeof(g->resource),"%s",resource);
    snprintf(g->save,sizeof(g->save),"%s",save);
    g->trace=getenv("POC_TRACE")?atoi(getenv("POC_TRACE")):0;
    if(readFile(g,"memory.bin",CODE,0x40000)!=240992)fail(m,"Fehlerhafte Spieldaten");
    font(g,"8",FONT8);
    font(g,"7b",FONT7);
    font(g,"13",FONT13);
    char topaz[PATH_MAX];
    snprintf(topaz,sizeof(topaz),"%s/topaz8-header.bin",g->resource);
    if (access(topaz,F_OK)==0) {
        readFile(g,"topaz8-header.bin",TOPAZ,52);
        readFile(g,"topaz8-strike.bin",TOPAZ+0x100,1536);
        readFile(g,"topaz8-locations.bin",TOPAZ+0x700,900);
        WL(TOPAZ+34,TOPAZ+0x100);
        WL(TOPAZ+40,TOPAZ+0x700);
        WL(TOPAZ+44,0);
        WL(TOPAZ+48,0);
    } else {
        // Keep the 8-pixel system font metrics using the disk's own glyphs.
        memcpy(str(TOPAZ),str(FONT8),52);
        WW(TOPAZ+24,8);
        WL(TOPAZ+44,0);
        WL(TOPAZ+48,0);
    }
    WL(4,EXEC);
    WW(EXEC+20,34);
    WW(GFX+20,34);
    WW(INTUITION+20,34);
    WL(PROCESS+0xac,CLI>>2);
    WL(CLI+0x10,(CLI+0x100)>>2);
    memcpy(str(CLI+0x100),"\013PortsOfCall",12);
    m->pc=CODE;
    A(7)=0x90000;
    A(0)=CLI+0x200;
    D(0)=0;
    push(m,0);
    WL(A(7)+4,0x10000);
    g->allocations[0]=(Allocation){0x100000,0xb00000,true};
    g->allocCount=1;
    g->x=160; g->y=100;
    g->now=172800000;
    g->show=true;
    g->menuEnabled=0xffff;
}
void disposeGame(Game *g) {
    if(!g)return;
    if(g->dir)closedir(g->dir);
    for(int i=0;i<64;i++) if(g->files[i])fclose(g->files[i]);
    free(g->cpu.ram);
    free(g->scene);
}
uint32_t allocate(Game *g,unsigned n) {
    if(!n || n>0xb00000) return 0;
    n=(n+7)&~7u;
    for (int i=0;i<g->allocCount;i++) {
        Allocation *b=g->allocations+i;
        if(!b->free||b->len<n)continue;
        if(b->len>n) {
            if(g->allocCount==1024) return 0;
            memmove(b+1,b,(g->allocCount-i)*sizeof(*b));
            g->allocCount++;
            b[1].addr+=n;
            b[1].len-=n;
            b->len=n;
        }
        b->free=false;
        memset(g->cpu.ram+b->addr,0,n);
        return b->addr;
    }
    return 0;
}
void release(Game *g,uint32_t addr) {
    for(int i=0;i<g->allocCount;i++) {
        Allocation *b=g->allocations+i;
        if(b->addr!=addr||b->free)continue;
        b->free=true;
        if(i>0&&b[-1].free){b--;i--;}
        while(i+1<g->allocCount&&b[1].free) {
            b->len+=b[1].len;
            memmove(b+1,b+2,(g->allocCount-i-2)*sizeof(*b));
            g->allocCount--;
        }
        return;
    }
}
static const char *fileName(const char *s) {
    const char *colon=strrchr(s,':');
    if(colon)s=colon+1;
    if(!strncasecmp(s,"games/",6))s+=6;
    if(strchr(s,'/')||strchr(s,'\\')||!strcmp(s,".")||!strcmp(s,"..")||!*s||strlen(s)>90)return NULL;
    return s;
}
static bool pathFor(Game *g,const char *name,char *path,bool write) {
    name=fileName(name);
    if(!name)return false;
    const char *data[]={"pictures.dat","sounds.dat","route.dat","filer.dat","PortsOfCall.info"};
    for (int j=0;j<5;j++) {
        if(strcasecmp(name,data[j]))continue;
        if(write && j!=3)return false;
        if(!write&&j==3) {
            snprintf(path,PATH_MAX,"%s/%s",g->save,data[j]);
            if(access(path,R_OK)==0)return true;
        }
        const char *file=data[j];
        if (j==0 && g->german) {
            snprintf(path,PATH_MAX,"%s/pictures-de.dat",g->resource);
            if (access(path,R_OK)==0) file="pictures-de.dat";
        }
        snprintf(path,PATH_MAX,"%s/%s",write?g->save:g->resource,file);
        return true;
    }
    size_t len=strlen(name);
    if(len<5||strcasecmp(name+len-4,".trp"))return false;
    snprintf(path,PATH_MAX,"%s/%s",g->save,name);
    return true;
}
static void dos(Game *g,unsigned fn) {
    Machine *m=&g->cpu;
    unsigned h=D(1);
    FILE *f=h<64?g->files[h]:NULL;
    char path[PATH_MAX];
    D(0)=0;
    switch(fn) {
    case 30: {
        const char *name=str(D(1));
        logCall(g,"open %s %u\n",name,D(2));
        if(!strcasecmp(name,"*")||!strcasecmp(name,"NIL:")) {D(0)=1;break;}
        if(!pathFor(g,name,path,D(2)!=1005)){g->ioError=205;break;}
        for(h=3;h<64;h++) if(!g->files[h])break;
        if(h>=64)break;
        f=fopen(path,D(2)==1006?"wb":D(2)==1004?"r+b":"rb");
        if(f) {g->files[h]=f;D(0)=h;} else g->ioError=205;
        break;
    }
    case 36: if(f){fclose(f);g->files[h]=NULL;} D(0)=1;break;
    case 42:
    case 48:
        if(!f || D(2)>=RAM_SIZE || D(3)>RAM_SIZE-D(2)) {D(0)=UINT32_MAX;break;}
        D(0)=fn==42?fread(str(D(2)),1,D(3),f):fwrite(str(D(2)),1,D(3),f);
        if(g->trace>1)logCall(g,"%s %u $%x %u -> %u\n",fn==42?"read":"write",h,D(2),D(3),D(0));
        break;
    case 54:D(0)=1;break;
    case 60:D(0)=2;break;
    case 66: {
        if(!f){D(0)=UINT32_MAX;break;}
        long old=ftell(f);
        int whence=(int32_t)D(3)<0?SEEK_SET:D(3)==0?SEEK_CUR:SEEK_END;
        D(0)=fseek(f,(int32_t)D(2),whence)?UINT32_MAX:old;
        break;
    }
    case 72:if(pathFor(g,str(D(1)),path,true))D(0)=unlink(path)==0;break;
    case 84: {
        const char *name=str(D(1));
        if(!strcasecmp(name,"games")||!strcasecmp(name,"games/")||!strcasecmp(name,"PoC:games")||!*name){
            snprintf(g->directory,sizeof(g->directory),"%s",g->save);
            D(0)=0x3000;
        }else if(pathFor(g,name,path,false)&&!access(path,F_OK))D(0)=0x3001;
        else g->ioError=205;
        break;
    }
    case 90:if(g->dir){closedir(g->dir);g->dir=NULL;}break;
    case 102: {
        if(g->dir)closedir(g->dir);
        g->dir=opendir(g->directory);
        if(g->dir){WL(D(2)+4,2);D(0)=1;}
        break;
    }
    case 108: {
        if(!g->dir)break;
        struct dirent *entry;
        while((entry=readdir(g->dir))){
            const char *name=entry->d_name;
            size_t len=strlen(name);
            if(len<=4||len>30||strcasecmp(name+len-4,".trp"))continue;
            WL(D(2)+4,0xfffffffd);
            memcpy(str(D(2)+8),name,len+1);
            D(0)=1;
            break;
        }
        if(!D(0))g->ioError=232;
        break;
    }
    case 126:case 216:break;
    case 132:D(0)=g->ioError;break;
    case 198:g->delay=D(1);g->wait=true;break;
    default:fail(m,"DOS-Aufruf");break;
    }
}
static void audioIO(Game *g,uint32_t req) {
    Machine *m=&g->cpu;
    int command=W(req+28),channel=-1;
    for(int i=0;i<4;i++)if(g->voices[i].request==req)channel=i;
    if(channel<0)for(int i=0;i<4;i++)if(!g->voices[i].running){channel=i;break;}
    if(channel<0)return;
    Voice *v=&g->voices[channel];
    if(command==3){
        uint32_t size=L(req+38),source=L(req+34);
        if(!size||source>=RAM_SIZE||size>RAM_SIZE-source)return;
        *v=(Voice){req,source,size,W(req+46),0,0,0,true};
    }
    if(command==3||command==12){
        v->rate=3546895.0/(W(req+42)?W(req+42):1)/48000.0;
        v->volume=(W(req+44)&127)/64.0f;
        if(g->trace>=1)fprintf(stderr,"audio: %x %u %.2f %.2f %d\n",v->source,v->length,v->rate,v->volume,v->cycles);
    }
}
static void mix(Game *g){
    memset(g->samples,0,sizeof(g->samples));
    for(int ch=0;ch<4;ch++){
        Voice *v=&g->voices[ch];
        for(int i=0;i<960&&v->running;i++){
            g->samples[i]+=(int8_t)g->cpu.ram[v->source+(int)v->phase]*v->volume/512.0f;
            v->phase+=v->rate;
            if(v->phase>=v->length){
                v->phase-=v->length;
                if((v->cycles&&!--v->cycles)||v->phase>=v->length)v->running=false;
            }
        }
    }
}
static void execCall(Game *g,unsigned fn) {
    Machine *m=&g->cpu;
    switch(fn) {
    case 108:fail(m,"Amiga Exec Alert");break;
    case 132:case 354:case 360:case 378:case 414:break;
    case 450:case 480:
        for(int i=0;i<4;i++)if(g->voices[i].request==A(1))g->voices[i].running=false;
        break;
    case 198:D(0)=allocate(g,D(0));break;
    case 210:release(g,A(1));break;
    case 216:D(0)=0x800000;break;
    case 294:D(0)=PROCESS;break;
    case 306:D(0)=0;break;
    case 330:D(0)=4;break;
    case 336:break;
    case 372:case 384:
        D(0)=0;
        if(g->readIndex!=g->writeIndex&&A(0)==PORT) {
            Event e=g->events[g->readIndex%256];
            if(fn==372)g->readIndex++;
            WL(MESSAGE+20,e.type);
            WW(MESSAGE+24,e.code);
            WW(MESSAGE+26,e.qualifier);
            WL(MESSAGE+28,e.gadget);
            WW(MESSAGE+32,e.x);WW(MESSAGE+34,e.y);
            WL(MESSAGE+36,g->now/1000);WL(MESSAGE+40,(g->now%1000)*1000);
            WL(MESSAGE+44,WINDOW);
            D(0)=MESSAGE;
        }else if(fn==384||++g->elapsed>=5)g->wait=true;
        break;
    case 408:case 552: {
        const char *name=str(A(1));
        logCall(g,"library %s\n",name);
        D(0)=!strcasecmp(name,"dos.library")?DOS:!strcasecmp(name,"graphics.library")?GFX:
            !strcasecmp(name,"intuition.library")?INTUITION:!strcasecmp(name,"diskfont.library")?DISKFONT:
            !strcasecmp(name,"icon.library")?ICON:0;
        break;
    }
    case 444: {
        const char *name=str(A(0));
        logCall(g,"device %s\n",name);
        uint32_t dev=!strcasecmp(name,"timer.device")?TIMER:!strcasecmp(name,"audio.device")?AUDIO:0;
        WL(A(1)+20,dev);
        D(0)=dev?0:UINT32_MAX;
        break;
    }
    case 468:
        D(0)=A(1);
        for(int i=0;i<4;i++)if(g->voices[i].request==A(1)&&g->voices[i].running){D(0)=0;g->wait=true;}
        break;
    case 456:case 462:case 474:
        if(L(A(1)+20)==AUDIO)audioIO(g,A(1));
        if(L(A(1)+20)==TIMER){
            WL(A(1)+32,g->now/1000);WL(A(1)+36,(g->now%1000)*1000);
        }
        D(0)=0;break;
    default:fail(m,"Exec-Aufruf");break;
    }
}
static void dispatch(Game *g) {
    Machine *m=&g->cpu;
    unsigned fn=A(6)-m->pc;
    if(g->trace>=2 || (g->trace&&A(6)!=GFX&&fn!=372&&fn!=378&&fn!=306&&fn!=84)) {
        logCall(g,"[%u] %06x -%d at %06x d0:%x d1:%x d2:%x d3:%x a0:%x a1:%x a2:%x\n",g->frame,A(6),fn,L(A(7)),D(0),D(1),D(2),D(3),A(0),A(1),A(2));
    }
    switch(A(6)) {
    case EXEC:execCall(g,fn);break;
    case DOS:dos(g,fn);break;
    case GFX:graphics(g,fn);break;
    case INTUITION:intuition(g,fn);break;
    case DISKFONT: {
        int h=W(A(0)+4);
        D(0)=h==13?FONT13:h==7?FONT7:FONT8;
        break;
    }
    case ICON:D(0)=0;break;
    case TIMER:D(0)=0;break;
    case AUDIO:audioIO(g,A(1));D(0)=0;break;
    default:fail(m,"Unbekannte Bibliothek");break;
    }
    if(!m->fault[0])m->pc=pop(m);
}
void tick(Game *g){
    Machine *m=&g->cpu;
    if(g->ended||m->fault[0]||g->requestPending)return;
    g->frame++;
    g->now+=20;
    mix(g);
    if(g->delay){g->delay--;return;}
    g->wait=false;
    g->elapsed=0;
    for(int i=0;i<600000&&!g->wait&&!m->fault[0];i++){
        if(!m->pc){g->ended=true;break;}
        // Project > Load normally returns to the old bridge without redrawing it.
        // On success consume the menu command and re-enter the common bridge
        // setup in this same stack frame. Leave cancel/error returns untouched.
        if(m->pc==0x17040 && D(0)==0){
            WL(A4-0x6f0a,0);
            m->pc=0x16f86;
        }
        // The globe, office and broker share the 1.1 company chooser.
        // Return the sole eligible owner's index and the normal success
        // result before any selector gadgets are created.
        if(m->pc==0x14cb6 && B(A4+0x31d7)==1 && !B(A4+0x31d8+0x2a) && !L(A4-0x77c4)){
            WL(L(A(7)+4),0);
            D(0)=0;
            m->pc=pop(m);
            continue;
        }
        // The intro moves the sign diagonally and clips it at the top.
        // Capture the position before the game swaps the two back buffers.
        if(g->scene&&m->pc==0x16960){
            g->scene->signX=(int32_t)L(A(5)-0x3c);
            g->scene->signY=(int32_t)L(A(5)-0x40);
            if(!g->scene->signVisible){
                g->scene->dockStart=g->frame;
                memcpy(g->scene->dockColors,g->colors+1,sizeof(g->scene->dockColors));
            }
            g->scene->signVisible=true;
        }
        if(g->scene&&m->pc==0x16b12)g->scene->signVisible=false;
        // End of the 1.1 picture decoder. A5 holds the zero-based image number and bitmap.
        if(g->german&&m->pc==0x16a7a)strcpy(str(0x40f08),"Willkommen bei Ports of Call!");
        // The telex types a character at a time, bypassing normal string
        // formatting. Localize the line base before applying the byte offset.
        if(g->german&&m->pc==0x11b88)D(1)=localized(g,D(1));
        if(m->pc==0x27c0c)pictureLoaded(g,L(A(5)+12),L(A(5)+8));
        if(m->pc>=DATA && m->pc<DATA+0x37e && (m->pc-DATA)%6==0) {
            g->lastCall=m->pc;
            // The 1.1 fleet report passes the 1966 subtotal to both the
            // 1981 and 1966 rows. Use its already computed 1981 tonnage
            // for that single formatting call, leaving ship data untouched.
            if(m->pc==0x401a4&&L(A(7))==0x19864&&L(A(7)+8)==0x19ad5)
                WL(A(7)+12,L(A(5)-0x1c));
            // The Classic company banner rounds cash to tenths of a million.
            // Retain the actual owner for HD, even if two firms have the same name.
            if(g->scene&&m->pc==0x401a4){
                uint32_t fmt=L(A(7)+8);
                if(fmt==0x187d3||fmt==0x187f6||fmt==0x2502d){
                    uint32_t owner=L(A(7)+12)-0x1c;
                    uint32_t delta=owner-(A4+0x31d8);
                    g->scene->company=delta%0x45e==0&&delta/0x45e<B(A4+0x31d7)?owner:0;
                }
            }
            // Localize format strings and labels before the game copies them.
            if(g->german&&(m->pc==0x401a4||m->pc==0x4019e)){
                uint32_t arg=A(7)+8;
                // Cargo is a separate %s on the route, arrival and globe cards.
                if(L(arg)==0x240b2 || L(arg)==0x25076 || L(arg)==0x132cb)WL(arg+4,localized(g,L(arg+4)));
                WL(arg,localized(g,L(arg)));
            }
            m->pc=L(m->pc+2);
        } else if(m->pc>=0xe00000)dispatch(g);
        else {
            if(g->trace>=3)fprintf(stderr,"%06x\n",m->pc);
            g->trapHistory[g->trapIndex++%32]=m->pc;
            step(m);
        }
    }
    if(m->fault[0]){
        fprintf(stderr,"%s, stack $%x, last call $%x\n",m->fault,A(7),g->lastCall);
        for(int i=0;i<32;i++)fprintf(stderr,"%x ",g->trapHistory[(g->trapIndex+i)%32]);
        fprintf(stderr,"\n");
    }
}
