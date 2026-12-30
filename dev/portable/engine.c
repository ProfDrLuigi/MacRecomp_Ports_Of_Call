// Same translated game, event queue and TRP layout on Windows and Android.
// Hosts call this API on their UI thread at the game's 50 Hz cadence.
#include "../scene.h"
#include <math.h>
#include <unistd.h>
#include <errno.h>
static Game *g;
static int music;
static uint8_t checkpoint[71+4*0x45e + 1024*0x78];
static size_t saved;
static void capture(void){
    Machine *m=&g->cpu;
    int count=B(A4+0x31d7);
    if(!g->menu||!(g->menuEnabled&8)||g->requestPending||g->ended||m->fault[0]||
       L(A4-0x77c4)||count<1||count>4)return;
    unsigned ships[1024],num=0;
    for(int i=0;i<count;i++){
        for(unsigned s=L(A4+0x31d8+i*0x45e + 0x52);s;s=L(s)){
            if(s<0x100000||s>0xc00000-0x78||num==1024)return;
            ships[num++]=s;
        }
    }
    uint8_t *p=checkpoint;
#define APPEND(addr,len) do{memcpy(p,str(addr),len);p+=(len);}while(0)
    APPEND(0x15fce,32);*p++=0x1a;*p++=B(A4+0x31d6);
    APPEND(A4+0x31d2,4);*p++=count;
    int32_t remaining=L(A4+0x31ce);
    if(remaining>0){
        remaining-=(int32_t)(g->now/1000-L(A4-0x77bc));
        if(remaining<0)remaining=300;
    }
    for(int i=3;i>=0;i--)*p++=(uint32_t)remaining>>(8*i);
    APPEND(A4+0x4354,4);APPEND(A4+0x4350,4);APPEND(A4-0x3904,12);
    APPEND(A4+0x31d8,count*0x45e);
    for(unsigned i=0;i<num;i++)APPEND(ships[i],0x78);
    APPEND(0x15fee,8);saved=p-checkpoint;
#undef APPEND
}
int snapshot(uint8_t *out){
    if(saved)memcpy(out,checkpoint,saved);
    return (int)saved;
}
void closeGame(void){
    if(g){disposeGame(g);free(g);g=NULL;}
    saved=music=0;
}
int openGame(const char *root,int lang){
    closeGame();
    char path[PATH_MAX];
    if(snprintf(path,sizeof path,"%s/Games",root)>=(int)sizeof path)return 0;
    g=calloc(1,sizeof *g);if(!g)return 0;
    initGame(g,root,path);
    if(!g->scene||g->cpu.fault[0]){closeGame();return 0;}
    if(lang==0)useGerman(g);
    return 1;
}
void command(int kind,int a,int b,int c){
    if(!g)return;
    Machine *m=&g->cpu;
    switch(kind){
    case 0:setMouse(g,a,b,c);break;
    case 1:
        if(a==3&&!strncasecmp(str(A4+0x46d6),"games/Autosave",14))a=4;
        menuCommand(g,a);break;
    case 2:
        if(a==13&&!g->active){
            for(unsigned p=L(WINDOW+62);p;p=L(p)){
                int id=W(p+38);
                if(id!=1&&id!=301&&id!=30401)continue;
                int x=sx(p+4)+W(p+8)/2,y=sx(p+6)+W(p+10)/2;
                setMouse(g,x,y,1);setMouse(g,x,y,0);return;
            }
            key(g,0x44,0);
        }else if(a==27)key(g,0x45,0);
        else if(g->active)typed(g,a);
        else key(g,a,0);
        break;
    case 3:if(g->requestPending)respond(g,a!=0);break;
    }
}
const char *messageText(void){
    if(!g)return "";
    Machine *m=&g->cpu;
    if(m->fault[0])return m->fault;
    return g->requestPending?str(g->request):"";
}
static unsigned rgb(int pen){
    unsigned c=g->colors[pen&31];
    return 0xff000000|(((c>>8)*17&255)<<16)|(((c>>4&15)*17)<<8)|(c&15)*17;
}
#include "hd.h"
// First 64000 ARGB pixels, then a short list of visible text runs for
// high-resolution fonts and translations that don't fit an Amiga font.
int advanceGame(int ticks,int *out,int16_t *audio,int smooth){
    if(!g)return -1;
    Machine *m=&g->cpu;
    for(int k=0;k<ticks&&k<5;k++){
        tick(g);capture();
        if(m->fault[0])return -2;
        if(g->ended)return -1;
        for(int i=0;i<960;i++){
            float v=g->samples[i];
            audio[k*960+i]=(int16_t)(v>=1?32767:v<=-1?-32767:v*32767);
        }
    }
    static uint8_t pixels[WIDTH*HEIGHT*4];
    drawFrame(g,pixels);
    if(g->german)classicLegends(g,pixels);
    Canvas *layer=canvas(g,L(SCREEN+0x244));
    if(layer){
        const Cell *cells=layer->cells;
        int picture=cells[70*WIDTH+80].picture;
        if(cells[10*WIDTH+10].picture==1)music=1;
        else if(music){
            if(cells[50*WIDTH+50].picture==13||picture==7||brokerLayout(m)==BrokerFloors)music=3;
            else if(picture==6||picture==8||(picture>=26&&picture<=33)||picture==GlobePicture+1||
                    cells[110*WIDTH+140].picture==36||cells[114*WIDTH+124].picture==2||
                    (music==3&&L(WINDOW+62)))music=2;
        }
    }
    out[139999]=64001;
    int visible[MaxLabels+1]={0},n=64001;
    for(int i=0;i<64000;i++){
        uint8_t *p=pixels+4*i;
        out[i]=0xff000000|p[0]<<16|p[1]<<8|p[2];
        if(!smooth||!layer)continue;
        Cell cell=layer->cells[i];
        if(cell.label&&cell.label<=MaxLabels)visible[cell.label]++;
    }
    if(smooth==2&&layer){
        Draw draw={out,64001}; heading(&draw,g,out,layer);out[139999]=draw.n;
    }
    for(int i=1;i<=MaxLabels;i++)if(visible[i] && out[139999]==64001){
        Label *l=&g->scene->labels[i-1];
        if(visible[i]!=l->w*l->h||l->x<0||l->y<0||l->x+l->w>320||l->y+l->h>200||
           l->h<6||l->w<6||!l->text[0])continue;
        int start=l->y*320+l->x;
        if(layer->cells[start].label!=i)continue;
        unsigned bg=rgb(layer->cells[start].paper),fg=rgb(l->color);
        if(bg==fg)continue;
        for(int y=0;y<l->h;y++)for(int x=0;x<l->w;x++)out[start+y*320+x]=bg;
        out[n++]=l->x;out[n++]=l->y;out[n++]=l->w;out[n++]=l->h;out[n++]=fg;
        for(unsigned char *s=(unsigned char*)l->text;*s;s++)out[n++]=*s;
        out[n++]=0;
    }
    out[64000]=n;
    return (g->menu?g->menuEnabled&0xffff:0)|(g->active?1<<16:0)|
        (g->requestPending?1<<17:0)|(music<<18)|(g->scene->signVisible?1<<20:0);
}
