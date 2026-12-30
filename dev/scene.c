#include "scene.h"
#include <sys/param.h>

// The renderer, input handling and soundtrack identify floors by the same
// original control list in both languages and both graphics modes.
BrokerLayout brokerLayout(Machine *m){
    uint32_t first=L(WINDOW+62);
    if(!first||W(first+38)!=1)return BrokerNone;
    uint32_t next=L(first);
    if(!next)return BrokerNone;
    int x=sx(first+4),y=sx(first+6),id=W(next+38);
    if(x==51&&y==181&&id==6&&sx(next+4)==51)return BrokerFloors;
    if(x==1&&y==186&&id==5&&sx(next+4)==211)return BrokerOffers;
    if(x==197&&y==186&&id==7&&sx(next+4)==260)return BrokerHighTech;
    return BrokerNone;
}

Canvas *canvas(Game *g,uint32_t bm){
    Machine *m=&g->cpu;
    if(!g->scene||!bm)return NULL;
    uint32_t plane=L(bm+8);
    if(!plane)return NULL;
    Canvas *empty=NULL;
    for(int i=0;i<10;i++){
        Canvas *c=&g->scene->layers[i];
        if(c->plane==plane)return c;
        if(!c->plane&&!empty)empty=c;
    }
    if(empty)empty->plane=plane;
    return empty;
}

void pictureLoaded(Game *g,uint32_t bm,int id){
    Machine *m=&g->cpu;
    Canvas *c=canvas(g,bm);
    if(!c||id<0||id>=PictureCount)return;
    memset(c->cells,0,sizeof(c->cells));
    c->sinking=(SinkingFrame){0};
    if(id==0)g->scene->vesselCount=g->scene->harbourCount=0;
    if(id==12)g->scene->manoeuvre=(Manoeuvre){0};
    if(id==21)g->scene->radarDX=g->scene->radarDY=0;
    if(id==6){g->scene->liftFloor=0;g->scene->liftOpening=0;}
    int w=MIN(W(bm)*8,WIDTH),h=MIN(W(bm+2),HEIGHT);
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        int pos=y*WIDTH+x;
        c->cells[pos]=(Cell){.uv=pos,.picture=id+1,.original=pixel(m,bm,x,y)};
    }
}
// The harbour loop calls the polygon renderer after rounding its position
// to whole pixels and its heading to degrees. Its parent frame still has
// all seven fractional bits and the same tick counts used by the hourglass.
void captureManoeuvre(Game *g){
    Machine *m=&g->cpu;
    if(L(A(5)+4)!=0x2b7ea)return;
    uint32_t loop=L(A(5)),hull=L(A4+0x4360);
    if(loop<0x50||loop>RAM_SIZE-32||!hull||hull>RAM_SIZE-48)return;
    int pivot=(int32_t)L(hull+4);
    Manoeuvre *ship=&g->scene->manoeuvre;
    *ship=(Manoeuvre){
        .x=(int32_t)L(loop-0x2c)/128.,.y=(int32_t)L(loop-0x30)/128.,
        .heading=(int32_t)L(loop-0x34)/128.,
        // Mode 2 blits an 11 x 11 raft centred on the second moving body.
        .rescue=L(loop+8)==2,
        .raftX=(int32_t)L(loop-0x4c)/128.,.raftY=(int32_t)L(loop-0x50)/128.,
        .stern=(int32_t)L(hull+8)-pivot,.bow=(int32_t)L(hull+24)-pivot,
        .timerX=L(A4+0x448a),.timerY=L(A4+0x448e),
        .elapsed=L(loop-0x1c),.limit=L(loop+0x1c)
    };
}

// Record one symbol per vessel during the map refresh. The blinking
// selection uses the same drawing routine, but a different caller.
void captureVessel(Game *g,int pen){
    Machine *m=&g->cpu;
    Scene *s=g->scene;
    if(!s||L(A(5)+4)!=0x15994||s->vesselCount>=MaxVessels)return;
    uint32_t caller=L(A(5));
    if(caller<20||caller>=RAM_SIZE)return;
    uint32_t vessel=L(caller-20);
    if(!vessel||vessel>RAM_SIZE-0x38)return;
    s->vessels[s->vesselCount++]=(Vessel){
        .lon=(int32_t)L(vessel+0x28),.lat=(int32_t)L(vessel+0x2c),
        .port=B(vessel+0x26),.pen=pen,.route=B(vessel+0x24),
        .direction=sx(vessel+0x34)
    };
}

// The game draws the rotating globe on a scratch bitmap before adding
// dialogs. Preserve the projection and the original pen for each pixel.
void captureGlobe(Game *g,uint32_t bm){
    Machine *m=&g->cpu;
    if(!g->scene)return;
    g->scene->globeMarker=(GlobeMarker){0};
    g->scene->latitude=(int32_t)L(A4+0x4412);
    g->scene->longitude=(int32_t)L(A4+0x441e);
    pictureLoaded(g,bm,GlobePicture);
}
void captureGlobeMarker(Game *g,int x,int y,int labelX,int labelY,bool homePort){
    Machine *m=&g->cpu;
    Scene *s=g->scene;
    if(!s)return;
    // The setup camera uses whole degrees. The ship view supplies a
    // separate target in tenths of degrees even as the camera rotates.
    int lon=homePort?s->longitude:(int32_t)L(A4+0x441a);
    int lat=homePort?s->latitude:(int32_t)L(A4+0x4416);
    int divisor=homePort?10:1;
    s->globeMarker=(GlobeMarker){x,y,labelX,labelY,0};
    for(int port=1;port<=28;port++){
        uint32_t entry=A4-0x36da+64*port;
        if((int32_t)L(entry)/divisor==lon&&(int32_t)L(entry+4)/divisor==lat){
            s->globeMarker.port=port;
            break;
        }
    }
}
void clearLayer(Game *g,uint32_t bm){
    Canvas *c=canvas(g,bm);
    if(!c)return;
    memset(c->cells,0,sizeof(c->cells));
    c->sinking=(SinkingFrame){0};
}
void eraseLabels(Game *g,uint32_t bm,int x,int y,int w,int h){
    Canvas *c=canvas(g,bm);
    if(!c)return;
    int right=MIN(WIDTH,x+w),bottom=MIN(HEIGHT,y+h);
    for(int j=MAX(0,y);j<bottom;j++)
        for(int i=MAX(0,x);i<right;i++)c->cells[j*WIDTH+i].label=0;
}
static int nextPanel(Scene *scene){
    if(scene->panelCount<MaxPanels)return ++scene->panelCount;
    bool used[MaxPanels+1]={0};
    for(int i=0;i<10;i++)if(scene->layers[i].plane)
        for(int j=0;j<PixelCount;j++)used[scene->layers[i].cells[j].panel]=true;
    for(int i=1;i<=MaxPanels;i++)if(!used[i])return i;
    return 0;
}

// A dialog may be drawn to a back buffer before it is copied to the
// screen. Attach the rectangle to the pixels so its lifetime follows the blit.
void fillPanel(Game *g,uint32_t bm,int x,int y,int w,int h,int pen){
    Canvas *c=canvas(g,bm);
    if(!c||w<=0||h<=0)return;
    Scene *scene=g->scene;
    int id=0;
    if(pen>=0&&w>=20&&h>=9&&x>=0&&y>=0&&x+w<=WIDTH&&y+h<=HEIGHT){
        for(int i=0;i<scene->panelCount;i++){
            Panel p=scene->panels[i];
            if(p.x==x&&p.y==y&&p.w==w&&p.h==h&&p.pen==pen){id=i+1;break;}
        }
        if(!id){
            id=nextPanel(scene);
            if(id)scene->panels[id-1]=(Panel){x,y,w,h,pen};
        }
    }
    int right=MIN(WIDTH,x+w),bottom=MIN(HEIGHT,y+h);
    for(int j=MAX(0,y);j<bottom;j++)for(int i=MAX(0,x);i<right;i++){
        Cell *cell=&c->cells[j*WIDTH+i];
        cell->label=0;
        cell->panel=id;
    }
}
// The Amiga erases sprites by clearing selected bitplanes. Pixel ownership
// survives those clears, so tracking the painted cells leaves a trail in HD.
// Each pass starts with one hull, even while it is completely off screen.
static void captureSinking(Machine *m,SinkingFrame *frame,int x,int y,int dx,int dy,int w,int h){
    if(x==216 && w==103 && h==24){
        frame->podX=dx;
        frame->podY=dy;
    }else if(y>=182 && w<=8 && h<=6){
        if(frame->bubbleCount<MaxAirBubbles)
            frame->bubbles[frame->bubbleCount++]=(SeaSprite){dx,dy,w,h};
    }else{
        // Match the source rectangle for either pose. Use the upright
        // dimensions throughout the turn to keep the HD hull rigid.
        *frame=(SinkingFrame){.podX=WIDTH};
        for(int i=0;i<14;i++){
            uint32_t pose=A4+0x24c0+16*i;
            if((int)L(pose)!=x || (int)L(pose+4)!=y)continue;
            uint32_t upright=A4+0x24c0+16*(i%7);
            frame->ship=i%7+1;
            frame->hull=(SeaSprite){dx,dy,L(upright+8),L(upright+12)};
            break;
        }
    }
}

void copyLayer(Game *g,uint32_t source,int x,int y,uint32_t dest,int dx,int dy,int w,int h,int mode){
    Canvas *src=canvas(g,source),*dst=canvas(g,dest);
    if(!dst)return;
    if(src && src->cells[0].picture==SinkingSprites+1 && dst->cells[0].picture==SinkingOcean+1){
        // Only the OR blits are sprites. The other copies restore sea and waves.
        if(mode==0xe0)captureSinking(&g->cpu,&dst->sinking,x,y,dx,dy,w,h);
        return;
    }
    int left=MAX(0,MAX(-x,-dx)),top=MAX(0,MAX(-y,-dy));
    int right=MIN(w,MIN(WIDTH-x,WIDTH-dx)),bottom=MIN(h,MIN(HEIGHT-y,HEIGHT-dy));
    if(left>=right||top>=bottom)return;
    int count=right-left;
    if(src==dst&&x==dx&&y==dy)return;
    if(!src){fillPanel(g,dest,dx,dy,w,h,-1);return;}
    Cell *from=src->cells;
    if(src==dst){
        memcpy(g->scene->temp,from,sizeof(g->scene->temp));
        from=g->scene->temp;
    }
    for(int j=top;j<bottom;j++){
        Cell *a=from+(y+j)*WIDTH+x+left,*b=dst->cells+(dy+j)*WIDTH+dx+left;
        if(mode==0xc0)memcpy(b,a,count*sizeof(*a));
        else if(mode==0xe0){
            for(int i=0;i<count;i++)if(a[i].picture||a[i].label)b[i]=a[i];
        }else for(int i=0;i<count;i++){b[i].label=0;b[i].panel=0;}
    }
}
static int nextLabel(Scene *scene){
    if(scene->labelCount<MaxLabels)return ++scene->labelCount;
    bool used[MaxLabels+1]={0};
    for(int i=0;i<10;i++)if(scene->layers[i].plane)
        for(int j=0;j<PixelCount;j++)used[scene->layers[i].cells[j].label]=true;
    for(int i=1;i<=MaxLabels;i++)if(!used[i])return i;
    return 0;
}
void trackLabel(Game *g,uint32_t bm,int x,int y,int w,int h,int color,const char *text){
    Machine *m=&g->cpu;
    Canvas *c=canvas(g,bm);
    if(!c||!text||!*text||w<=0||h<=0||x>=WIDTH||y>=HEIGHT)return;
    int id=nextLabel(g->scene);
    if(!id)return;
    Label *label=&g->scene->labels[id-1];
    *label=(Label){.x=x,.y=y,.w=w,.h=h,.color=color};
    strlcpy(label->text,text,sizeof(label->text));
    int histogram[32]={0},paper=0;
    int right=MIN(WIDTH,x+w),bottom=MIN(HEIGHT,y+h);
    for(int j=MAX(0,y);j<bottom;j++)for(int i=MAX(0,x);i<right;i++){
        int index=pixel(m,bm,i,j)&31;
        if(index!=color&&++histogram[index]>histogram[paper])paper=index;
    }
    for(int j=MAX(0,y);j<bottom;j++)for(int i=MAX(0,x);i<right;i++){
        Cell *cell=&c->cells[j*WIDTH+i];
        cell->label=id;
        cell->paper=paper;
        cell->ink=pixel(m,bm,i,j)&31;
    }
}
