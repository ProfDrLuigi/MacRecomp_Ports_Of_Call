// Resolution-independent drawing commands. The Windows and Android backends
// keep decoded bitmaps in their own caches, and draw with native text metrics.
#include <float.h>
#include <sys/param.h>
typedef struct {double x,y;} CGPoint;
typedef struct {double width,height;} Size;
typedef struct {CGPoint origin;Size size;} MapRect;
typedef int BOOL;
static const MapRect mapCoordinates={{5,16},{243,126}};
#define CGPointMake(x,y) ((CGPoint){x,y})
#define CGPointZero ((CGPoint){0,0})
#define CGPointEqualToPoint(a,b) ((a).x==(b).x&&(a).y==(b).y)
#include "routes.h"

typedef struct {int *q,n;} Draw;
enum {Box=1,Disc,Stroke,Image,Text,Projection,Clip,Restore,Tile,Frame,Relief};
static void emit(Draw *d,int op,double x,double y,double w,double h,int a,int b,const char *s){
    int len=s?strlen(s):0;
    if(d->n+8+len>=139999)return;
    int *p=d->q+d->n;
    p[0]=op;p[1]=lround(x*100);p[2]=lround(y*100);p[3]=lround(w*100);p[4]=lround(h*100);
    p[5]=a;p[6]=b;p[7]=len;
    for(int i=0;i<len;i++)p[8+i]=(unsigned char)s[i];
    d->n+=8+len;
}
#define box(x,y,w,h,c) emit(d,Box,x,y,w,h,c,0,NULL)
#define edge(x,y,w,h,c) emit(d,Frame,x,y,w,h,c,0,NULL)
#define dot(x,y,r,c) emit(d,Disc,(x)-(r),(y)-(r),2*(r),2*(r),c,0,NULL)
#define line(x,y,u,v,c,t) emit(d,Stroke,x,y,u,v,c,lround(100*(t)),NULL)
#define pic(name,x,y,w,h) emit(d,Image,x,y,w,h,0,0,name)
#define title(s,x,y,w,h,c) emit(d,Text,x,y,w,h,c,1,s)
#define label(s,x,y,w,h,c) emit(d,Text,x,y,w,h,c,0,s)
#define brass 0xe7b867
#define ivory 0xfff0d4
#define deep 0x092033
static uint32_t *world;
enum {AtlasW=1729,AtlasH=910,GlobePixels=576};
void setWorld(const uint32_t *p){
    if(!world)world=malloc(AtlasW*AtlasH*4);
    if(world)memcpy(world,p,AtlasW*AtlasH*4);
}
void globeMap(uint32_t *dst,int lon,int lat){
    if(!world)return;
    const float r=M_PI/180.f,cl=cosf(lat*r),sl=sinf(lat*r);
    for(int i=0;i<GlobePixels*GlobePixels;i++){
        float x=(i%GlobePixels+.5f)/288.f-1,y=1-(i/GlobePixels+.5f)/288.f,z=1-x*x-y*y;
        if(z<=0){dst[i]=0;continue;}
        z=sqrtf(z);
        float b=asinf(fminf(1,fmaxf(-1,y*cl+z*sl)))/r;
        float a=atan2f(x,z*cl-y*sl)/r+lon;
        int u=(int)floorf((a+180)/360*AtlasW),v=(int)((90-b)/180*AtlasH);
        unsigned c=world[MIN(AtlasH-1,MAX(v,0))*AtlasW+((u%AtlasW)+AtlasW)%AtlasW];
        float f=.52f+.53f*z-.20f*x+.18f*y;
        int grid=fabsf(remainderf(a,20))<.13f||fabsf(remainderf(b,20))<.13f?42:0;
        dst[i]=0xff000000|(MIN(255,(int)(((c>>16)&255)*f)+grid)<<16)|
            (MIN(255,(int)(((c>>8)&255)*f)+grid)<<8)|MIN(255,(int)((c&255)*f)+grid);
    }
}
static int water(double x,double y){
    if(!world)return 0;
    int u=(x-5)*AtlasW/243,v=(y-16)*AtlasH/126;
    if(u<5||v<5||u>=AtlasW-5||v>=AtlasH-5)return 0;
    for(int j=-4;j<=4;j+=2)for(int i=-4;i<=4;i+=2){
        unsigned c=world[(v+j)*AtlasW+u+i];
        int b=c&255,g=(c>>8)&255,r=(c>>16)&255;
        if(r>75||b<=g||b<r+25)return 0;
    }
    return 1;
}
static void panel(Draw *d,float x,float y,float w,float h,int c){
    box(x+.65,y+.85,w,h,0x030f19);box(x,y,w,h,c);
    edge(x,y,w,h,brass);
}
static void bridge(Draw *d,Game *g,int *src,int *seen){
    Machine *m=&g->cpu;Scene *s=g->scene;
    box(0,0,320,200,0x07131f);pic("scenes/chart.jpg",0,0,320,200);
    box(0,0,320,12,deep);line(0,12,320,12,brass,.35);
    pic("bridge/emblem.png",7,1,34,10);title("Ports of Call",47,.6,72,11,ivory);
    panel(d,3,14,247,130,0x112f48);pic("world.png",5,16,243,126);
    const char *names[]={"bridge/globe.png","bridge/office.png","bridge/broker.png"};
    const char *txt[]={"GLOBUS","B\334RO","SCHIFFSMAKLER","GLOBE","OFFICE","SHIP BROKER"};
    for(int i=0;i<3;i++){
        float y=15+i*44;
        panel(d,253,y,63,41,0x102e43);
        pic(names[i],i?257:270,y+2,i?55:29,27);
        title(txt[(g->german?0:3)+i],254,y+30,61,9,ivory);
    }
    for(int p=1;p<=28;p++){
        CGPoint a=atlasPoint(ports[p]);dot(a.x,a.y,1.52,0x4a2d0b);dot(a.x,a.y,1.15,0xffbb33);dot(a.x,a.y-.35,.65,0xfff6d8);
    }
    for(int i=0;i<s->harbourCount;i++){
        Harbour h=s->harbours[i];if(h.x<6||h.y<18||h.x>239||h.y>137)continue;
        char n[8];snprintf(n,sizeof n,"%d",h.number);
        panel(d,h.x,h.y,10,9,deep);title(n,h.x,h.y,10,9,ivory);
    }
    for(int i=0;i<s->vesselCount;i++){
        Passage v=passageFor(g,s->vessels[i]);double step=0;
        for(int j=1;j<v.count;j++){
            CGPoint a=v.path[j-1],b=v.path[j];double w=b.x-a.x,h=b.y-a.y,len=hypot(w,h);
            if(len<.1)continue;
            for(;step<len;step+=2.25){
                double x=5+fmod(a.x-5+step*w/len+2430,243),y=a.y+step*h/len;
                if(water(x,y))dot(x,y,.44,0xffffff);
            }
            step-=len;
        }
        double x=5+fmod(v.ship.x-5+2430,243),y=v.ship.y,dir=v.west?-1:1;
        line(x-5,y+.5,x+5,y+.5,0x031522,2);line(x-5*dir,y-.6,x+5.7*dir,y-.6,ivory,1.2);
        line(x-4*dir,y+1.5,x+4*dir,y+1.5,0xb9451e,.45);
        box(x-dir*3.4-1,y-2.7,2,2,ivory);line(x+dir*2,y,x+dir*2,y-4,ivory,.52);
    }
    pic("bridge/console.jpg",-2.14,145.4,323.5,54.98);
    int running=((src[168*320+19]>>16)&255)>128;
    if(running){panel(d,10,160,56,28,0xb0150e);title(g->german?"STOPP":"STOP",13,166,50,16,ivory);}
    double cx=96.95,cy=172.1,angle=(L(A4-0x6cae)%72)*M_PI/36;
    dot(cx,cy,17.4,0x080f15);
    for(int i=0;i<60;i++){
        double u=sin(i*M_PI/30),v=-cos(i*M_PI/30),r=i%5?15.6:13.6;
        line(cx+r*u,cy+r*v,cx+16.9*u,cy+16.9*v,ivory,i%5?.28:.65);
    }
    line(cx,cy,cx+15.6*sin(angle),cy-15.6*cos(angle),ivory,.76);dot(cx,cy,1.4,brass);
    int day=0;
    for(int i=0;i<7;i++)if(((src[167*320+138+15*i]>>16)&255)<60)day=i;
    for(int i=0;i<7;i++){
        float x=125+i*16.64;char n[]={49+i,0};
        panel(d,x,155.6,13.4,12.6,i==day?0x00848c:0x10161c);
        title(n,x+1,156,11.4,11.2,ivory);
    }
    int numbers[2]={0};
    for(int i=1;i<=s->labelCount;i++)if(seen[i]){
        Label *l=s->labels+i-1;
        if(l->y>=181&&l->x>=140&&l->x<=224)numbers[l->x>=180]=MAX(0,atoi(l->text));
    }
    for(int i=0;i<2;i++){
        int n=numbers[i];char t[18];snprintf(t,sizeof t,"%d",n);
        int x=i?188:129;box(x,176,23,12,0x050809);title(t,x,176,23,12,ivory);
        box(x+24,177,29,10,0x404141);
        title(i?(g->german?(n==1?"JAHR":"JAHRE"):(n==1?"YEAR":"YEARS")):(g->german?(n==1?"WOCHE":"WOCHEN"):(n==1?"WEEK":"WEEKS")),x+24,177,29,10,ivory);
    }
    box(251,156,60,33,0x050a0d);
    for(int y=159;y<=194;y++)if(pixel(m,L(SCREEN+0x244),257,y)==6)
        box(250.6,159.4+(y-159)*.806,56.9,.85,rgb(6));
    for(int p=0;p<4;p++){
        int x=261+p*13;float dx=254.67f+p*13.21f;
        for(int j=159;j<=194;){
            if(pixel(m,L(SCREEN+0x244),x,j)!=20+p){j++;continue;}
            int start=j;
            while(j<=194&&pixel(m,L(SCREEN+0x244),x,j)==20+p)j++;
            float y=159.4f+(start-159)*.806f,height=(j-start)*.806f;
            box(dx,y,7.15,height,rgb(20+p));box(dx+7.13,y,3.04,height,rgb(13));
        }
    }
}
#include "hazards.h"
// Use the real collision polygons. The host caches this 4x relief as a bitmap
// for the entire encounter. Pixels enter and leave this API as opaque ARGB.
static SeaField obstacle;
int reliefMap(uint32_t *pixels){
    SeaSample *grid=malloc(ReliefStride*ReliefRows*sizeof(*grid));
    if(!grid)return 0;
    for(int y=0;y<ReliefRows;y++)for(int x=0;x<ReliefStride;x++){
        float u=x/(float)ReliefScale,v=y/(float)ReliefScale;
        grid[y*ReliefStride+x]=seaRelief(obstacle.material,u,v,seaDistance(&obstacle,u,v));
    }
    for(int y=0;y<ReliefRows-1;y++)for(int x=0;x<ReliefStride-1;x++){
        const SeaSample *s=grid+MAX(y,1)*ReliefStride+MAX(x,1);
        if(s->distance<-7)continue;
        uint32_t *dst=pixels+y*(ReliefStride-1)+x,c=*dst;
        SeaRGB col=seaSurface(obstacle.material,s,(SeaRGB){c>>16&255,c>>8&255,c&255});
        uint32_t r=MIN(255,MAX(0,col[0])),v=MIN(255,MAX(0,col[1])),b=MIN(255,MAX(0,col[2]));
        *dst=0xff000000|r<<16|v<<8|b;
    }
    free(grid);return 1;
}
static void sea(Draw *d,Game *g,Canvas *c){
    Machine *m=&g->cpu;Scene *s=g->scene;
    SeaMaterial material;
    uint32_t field=seaLayout(m,&material);
    if(field){
        obstacle=(SeaField){.material=material};
        if(!seaContours(m,field,&obstacle))return;
        emit(d,Relief,0,0,320,200,field,material,"harbour/water.jpg");
    }else emit(d,Tile,0,0,320,200,0,0,"harbour/water.jpg");
    if(!field&&!s->manoeuvre.rescue){
    // Restore the exact wharf outline using horizontal runs of original map cells.
    for(int y=0;y<200;y++){
        int start=-1;
        for(int x=0;x<=320;x++){
            int ground=0;
            if(x<320){
                Cell a=c->cells[y*320+x];int u=a.uv%320,v=a.uv/320;
                int waterTile=u>=198&&u<262&&v>=124&&v<156;
                int pen=pixel(m,L(SCREEN+0x244),x,y);
                // The plaque overwrites quay pixels with the old name's outline.
                ground=a.picture==13&&(!waterTile||pen==30||pen==31||a.label&&y<10&&x>219);
            }
            if(ground&&start<0)start=x;
            if(!ground&&start>=0){emit(d,Tile,start,y,x-start,1,0,0,"harbour/quay.jpg");start=-1;}
        }
    }
    enum {Warehouse,Shed,Tank,Crane,Truck,Car,Tree,Container};
    const char *art[]={"warehouse","shed","tank","crane","lorry","car","tree","container"};
    static int heads[64000],next[64000];
    memset(heads,0,sizeof heads);
    for(int i=63999;i>=0;i--){
        Cell a=c->cells[i];
        if(a.picture==13&&a.uv<64000){next[i]=heads[a.uv];heads[a.uv]=i+1;}
    }
    for(int n=-16;n<=58;n++){
        uint32_t entry=A4-0x14b2+16*n;
        int x=L(entry),y=L(entry+4),w=L(entry+8)-x+1,h=L(entry+12)-y+1;
        if(x<0||y<0||w<1||h<1||w>320-x||h>200-y)continue;
#include "props.h"
        for(int k=heads[x+320*y]-1;k>=0;k=next[k]-1){
            Cell a=c->cells[k];
            int px=k%320,py=k/320;
            if(px+w>320||py+h>200)continue;
            Cell mid=c->cells[k+w/2+320*(h/2)];
            if(mid.uv!=a.uv+w/2+320*(h/2))continue;
            char key[64];snprintf(key,sizeof key,"harbour/%s.png",art[kind]);
            emit(d,Image,px+w*.5,py+h*.5,turns%2?h:w,turns%2?w:h,turns*90,1,key);
        }
    }
    }
    Manoeuvre p=s->manoeuvre;
    if(p.limit&&!p.rescue){
        int x0=L(A4+0x4476),x1=L(A4+0x447a),y0=L(A4+0x447e),y1=L(A4+0x4482);
        int angle=x0<0?180:L(A4+0x4486);
        x0=MAX(0,x0);
        if(x1>x0&&x1<320&&y0>=0&&y1>y0&&y1<200&&angle%90==0){
            float a=(x1-x0)*.5,b=(y1-y0)*.5;
            if(angle%180){float swap=a;a=b;b=swap;}
            float cx=(x0+x1+1)*.5,cy=(y0+y1+1)*.5,co=cos(angle*M_PI/180),si=sin(angle*M_PI/180);
            CGPoint v[]={{-a,-b},{a-4,-b},{a,0},{a-4,b},{-a,b}};
            for(int j=0;j<5;j++){
                CGPoint f=v[j],t=v[(j+1)%5];
                line(cx+co*f.x-si*f.y,cy+si*f.x+co*f.y,cx+co*t.x-si*t.y,cy+si*t.x+co*t.y,0x68fff4,.94);
            }
        }
    }
    if(p.rescue){
        dot(p.raftX,p.raftY,5,0x402918);dot(p.raftX,p.raftY,4.6,0xffba24);
        dot(p.raftX,p.raftY,3.2,0x704734);dot(p.raftX,p.raftY,2.4,0xff8730);
        line(p.raftX-1.6,p.raftY,p.raftX+1.6,p.raftY,ivory,.7);
    }
    if(p.bow>p.stern){
        double r=p.heading*M_PI/180,shift=(p.bow+p.stern)*.5;
        emit(d,Image,p.x+shift*cos(r),p.y+shift*sin(r),p.bow-p.stern,7,lround(p.heading*100),2,"harbour/freighter.png");
    }
    if(p.limit&&(unsigned)p.timerX<320&&(unsigned)p.timerY<200){
        double x=MIN(p.timerX,p.timerY+48>75?248:294),y=MIN(p.timerY,150);
        panel(d,x,y,25,48,deep);title(g->german?"ZEIT":"TIME",x,y+37,25,9,ivory);
        line(x+3,y+3,x+22,y+35,ivory,.6);line(x+22,y+3,x+3,y+35,ivory,.6);
        float left=1-fmin(1,p.elapsed/(double)p.limit);
        for(int k=4;k<=34;k++){
            if(k<19-15*sqrt(left)||(k>=19&&k<19+15*sqrt(left)))continue;
            double radius=abs(k-19)*.55;box(x+12.5-radius,y+k,radius*2,1.15,brass);
        }
        if(left>0)box(x+12.25,y+19,.5,15*sqrt(left),brass);
        box(x+1,y+46,23*left,1.3,0x56e1ce);
    }
    panel(d,275,75,44,124,deep);
    title(g->german?"VOR":"FWD",278,77,38,10,ivory);title(g->german?"ZUR.":"REV",278,88,38,9,ivory);
    panel(d,292,104,11,82,0x07121b);
    for(int i=0;i<21;i++){
        int y=106+i*4,l=i%5?2:5;
        box(291-l,y,l,.4,brass);box(304,y,l,.4,brass);
    }
    box(296,105,2,80,0x83a6ac);box(291,MAX(105,MIN(185,s->throttle))-1,12,3,brass);
    box(307,MAX(105,MIN(185,s->speed)),5,1,0x62f9ed);
    box(281,191,32,1,ivory);box(MAX(282,MIN(312,s->rudder))-1.4,188,3,8,brass);
}
static void radar(Draw *d,Game *g,int *src){
    Scene *s=g->scene;
    box(0,0,320,200,0x939698);
    panel(d,14,47,156,132,0x53595c);panel(d,182,47,96,132,0x52595d);
    box(18,6,145,18,0xeccba3);title("MK IX.3.2   RADAR",20,6,139,12,deep);title("MADE IN JAPAN",30,17,115,6,deep);
    for(int k=0;k<6;k++){int x=19+k*26;panel(d,x,29,13,12,(src[35*320+x+5]&0xff00)>0x9600?0x08ee31:0x045c19);}
    for(int i=0;i<60;i++)for(int j=0;j<(i<6?9:2);j++)box(304-16*j,10+i*3,9,.9,0x282e2e);
    int x=88,y=112;
    dot(x,y,63,0x141d18);dot(x,y,61.8,0x005306);dot(x,y,41.5,0x082a14);
    dot(x,y,40.9,0x04640d);dot(x,y,21,0x082a14);dot(x,y,20.4,0x05630c);
    line(x-62,y,x+62,y,0x001d0a,.6);line(x,y-62,x,y+62,0x001d0a,.6);
    double length=hypot(s->radarDX,s->radarDY);
    if(length>0)line(x,y,x+61*s->radarDX/length,y+61*s->radarDY/length,0x6bfd69,.52);
    for(int j=51;j<=173;j++)for(int i=27;i<150;i++){
        unsigned col=src[j*320+i];
        if((i-x)*(i-x)+(j-y)*(j-y)<3700&&((col>>8)&255)>199&&(col&255)<120)dot(i,j,.47,0x65fe57);
    }
    edge(86,106,4,12,ivory);title(g->german?"VOR":"FWD",184,69,18,10,ivory);
    title(g->german?"ZUR":"REV",184,98,18,10,ivory);
    box(203,59,20,60,ivory);box(242,59,13,60,0x151d22);
    for(int k=59;k<119;k++){
        if((src[k*320+213]&255)<145)line(203,k,223,k,0x251e15,.7);
        if((src[k*320+247]&255)>160)line(242,k,255,k,ivory,.7);
    }
    box(185,130,80,12,0x162023);box(185,155,80,10,ivory);
    for(int i=185;i<265;i++)if((src[160*320+i]&255)<120)box(i,154,1,13,0xa0280d);
    title("PORT",186,166,35,10,ivory);title("STBD",234,166,32,10,ivory);
    for(int i=0;i<3;i++){dot(32+34*i,189,7,0x43484a);dot(32+34*i,188,6,ivory);box(31+34*i,182,1,6,deep);}
    (void)s;
}
static void heading(Draw *d,Game *g,int *src,Canvas *c){
    Machine *m=&g->cpu;Scene *s=g->scene;
    int seen[MaxLabels+1]={0},coverage[MaxPanels+1]={0};
    int used[PictureCount+1]={0},at[PictureCount+1]={0},kind=0;
    for(int i=0;i<64000;i++){
        Cell a=c->cells[i];
        if(a.picture&&a.picture<=PictureCount){
            if(!used[a.picture])at[a.picture]=i;
            if(++used[a.picture]>used[kind])kind=a.picture;
        }
        if(a.panel&&a.panel<=MaxPanels)coverage[a.panel]++;
        if(a.label&&a.label<=MaxLabels&&a.ink==s->labels[a.label-1].color&&
           (src[i]&0xffffff)==(rgb(a.ink)&0xffffff))seen[a.label]++;
    }
    int id=kind-1;
    int onBridge=c->cells[10*320+10].picture==1;
    int port=c->cells[110*320+140].picture==36;
    int inSea=c->cells[50*320+50].picture==13;
    int isRadar=c->cells[112*320+87].picture==22;
    int full=0;
    int accounts=!c->cells[20*320+10].picture&&g->colors[0]==0x452&&g->colors[2]==0x9a9;
    BrokerLayout broker=brokerLayout(m);
    int floors=broker==BrokerFloors;
    int market=g->colors[0]==0xdcb&&g->colors[4]==0x059&&g->colors[14]==0xba9;
    int ships=0;
    int headerDrawn=0;
    char asset[80];
    if(s->signVisible){
        pic("scenes/9.jpg",0,0,320,200);
        title("WORLD",201,87,32,7,ivory);title("SHIPPING",200,94,34,7,ivory);
        title("AEGIS",265,108,20,6,ivory);
        float x=s->signX+24,y=MIN(0,s->signY)-5;
        pic("scenes/34.png",x,y,124,196);
        title("PORTS",x+13,y+95,98,25,ivory);title("OF CALL",x+9,y+121,106,23,ivory);
        title("Rolf-Dieter Klein",x+8,y+156,108,11,ivory);title("Martin Ulrich",x+8,y+169,108,11,ivory);
        full=1;
    }else if(onBridge){bridge(d,g,src,seen);full=1;}
    else if(inSea){
        sea(d,g,c);if(d->n==64001)return;full=1;
    }
    else if(isRadar){radar(d,g,src);full=1;}
    else if(port){
        Cell a=c->cells[50*320+225];
        int slot=(2-a.uv/320/67)*3+(a.uv%320)/93;
        int city=a.picture==14?(slot==8?10:1+slot):a.picture==15?11+slot:a.picture==16?20+slot:9;
        snprintf(asset,sizeof asset,"ports/%d.jpg",MAX(1,MIN(28,city)));
        box(0,0,320,200,0x263442);
        for(int i=0;i<40;i++)for(int j=0;j<20;j++)dot(3+7*j,3+5*i,.8,0x111f2a);
        for(int i=0;i<8;i++){dot(144,8+i*12,1.5,brass);dot(313,8+i*12,1.5,brass);}
        panel(d,4,4,130,89,deep);panel(d,31,100,89,98,deep);
        panel(d,148,5,160,103,0x172b3b);pic(asset,173,18,98,66);edge(173,18,98,66,brass);
        panel(d,144,111,174,88,deep);
        title(g->german?"Kapit\344nsbefehle":"Captain's orders",32,109,86,14,ivory);
        const char *orders[]={"REPARATUR","TANKEN","CHARTER","AUFLEGEN","LADEN",
                              "REPAIR","REFUEL","CHARTER","LAY UP","LOAD"};
        for(int i=0;i<5;i++){
            int y=134+i*12;
            int pressed=g->pressed&&sx(g->pressed+4)==41&&sx(g->pressed+6)==y;
            panel(d,41,y,69,9,pressed?0x047674:0x174366);
            title(orders[(g->german?0:5)+i],42,y,67,9,ivory);
        }
        full=1;
    }else if(used[38]>1000){
        int i=at[38],u=c->cells[i].uv;
        float x=i%320-u%320+100,y=i/320-u/320+100;
        pic("scenes/chart.jpg",0,0,320,200);
        dot(x,y,97,brass);emit(d,Projection,x-96,y-96,192,192,s->longitude,s->latitude,NULL);
        GlobeMarker mark=s->globeMarker;
        if(mark.labelX){
            line(mark.x,mark.y,mark.labelX,mark.labelY,brass,.55);
            dot(mark.x,mark.y,3,ivory);dot(mark.x,mark.y,2.4,0xc42f15);dot(mark.x,mark.y,.9,ivory);
        }
        full=1;
    }else if(id==8){
        pic("scenes/chart.jpg",0,0,320,200);
        title(g->german?"Entwickelt von":"Developed by",55,17,210,18,ivory);
        pic("scenes/klein.jpg",60,45,82,82);pic("scenes/ulrich.jpg",178,45,82,82);
        edge(60,45,82,82,brass);edge(178,45,82,82,brass);
        title("Rolf-Dieter Klein",49,132,105,14,ivory);title("Martin Ulrich",167,132,105,14,ivory);
        return;
    }else if((id>=2&&id<=6)||id==9||id==10||id==11||(id>=16&&id<=18)||id==20||id==23||id==24){
        int bg=id==11?10:id;
        snprintf(asset,sizeof asset,"scenes/%d.jpg",bg);
        pic(asset,0,0,320,200);full=1;
        if(bg==6){
            int width=MIN(50,MAX(0,s->liftOpening*50/23));
            if(width>0){
                emit(d,Clip,160-width*.5,96,width,54,0,0,NULL);
                pic("scenes/lift.jpg",135,96,50,54);
                emit(d,Restore,0,0,0,0,0,0,NULL);
            }
            box(139,87.6,42,6.1,0x563515);
            for(int i=0;i<7;i++)dot(142.8+5.8*i,90.7,2,i==6-s->liftFloor?0xf9ba44:0x211710);
        }
        if(bg==10){
            Cell pose=c->cells[84*320+24];
            int row=pose.uv/320,index=(row-16)/20;
            if(pose.picture==12&&row>=16&&index<5){
                float scale=index==3?1.1236:index==4?1.032:1;
                float y=70.9+(220-(index==3?241:index==4?231:220)*scale)/15;
                snprintf(asset,sizeof asset,"events/rescue-%d.png",index);
                emit(d,Clip,0,0,320,100.1,0,0,NULL);
                pic(asset,46-27*scale,y,54*scale,32.4*scale);
                emit(d,Restore,0,0,0,0,0,0,NULL);
            }
        }
        if(bg==23&&c->sinking.ship){
            SeaSprite hull=c->sinking.hull;
            snprintf(asset,sizeof asset,"ships/%d.png",25+c->sinking.ship);pic(asset,hull.x,hull.y,hull.w,hull.h);
            SinkingFrame *f=&c->sinking;
            if(f->podX<320)pic("events/dolphin.png",f->podX,f->podY,31,9);
            for(int i=0;i<f->bubbleCount;i++){
                SeaSprite bubble=f->bubbles[i];
                dot(bubble.x,bubble.y,MAX(1,bubble.w*.4),0xc0e8f4);
                dot(bubble.x,bubble.y,MAX(.6,bubble.w*.32),0x246184);
            }
        }
    }else if(floors){
        box(0,0,320,200,0x31376e);full=1;
    }else if(used[26]||used[27]||used[28]||used[29]||used[30]||used[31]||used[32]||used[33]){
        box(0,0,320,200,0xe1d1bc);full=ships=1;
    }
    for(int i=26;i<=34;i++)if(used[i]>10&&!onBridge&&!port&&!inSea){
        int k=at[i],uv=c->cells[k].uv;
        float x=k%320-uv%320,y=k/320-uv/320;
        int w=(int[]){118,236,195,166,197,165,191,162,30}[i-26];
        int h=(int[]){137,53,37,37,36,36,33,33,22}[i-26];
        if(i==26)strcpy(asset,"scenes/25.jpg");
        else if(i==34)strcpy(asset,"scenes/33.png");
        else snprintf(asset,sizeof asset,"ships/%d.png",i-1);
        pic(asset,x,y,w,h);
    }
    if(!full&&!s->panelCount&&!s->labelCount)return;
    for(int j=1;j<=s->panelCount;j++)if(coverage[j]){
        Panel p=s->panels[j-1];int color=rgb(p.pen)&0xffffff;
        if(coverage[j]<p.w*p.h/3||p.h<9||p.w<28||p.h>180)continue;
        if(onBridge&&p.y>146)continue;
        if(inSea&&p.x>=274&&p.y>=74)continue;
        if(p.x==0&&p.y==0&&p.w>=319&&p.h<=18){box(0,0,320,p.h,0xb41b18);continue;}
        if(!c->cells[20*320+10].picture&&g->colors[0]==0xa87&&p.x==140&&p.y==160&&p.h==40){
            panel(d,140,160,180,40,0x482613);
            for(int j=0;j<2;j++)panel(d,221,162+20*j,34,15,src[(170+20*j)*320+238]);
            continue;
        }
        if(p.w<44&&p.h<20)continue;
        if(p.h<=18&&p.w<280&&p.y>15&&(full||accounts))continue;
        if(color==0xff0000)color=0x8c2826;
        else if(accounts&&p.pen==2)color=0x496351;
        else if(accounts&&p.pen==3)color=0x894441;
        else if(color!=0xffffff)color=0x102f45;
        panel(d,p.x+.4,p.y+.4,p.w-.8,p.h-.8,color);
    }
    // A control's frame always follows its original hit rectangle.
    int count=0;
    for(unsigned p=L(WINDOW+62);p&&count++<96;p=L(p)){
        int x=sx(p+4),y=sx(p+6),w=W(p+8),h=W(p+10),t=W(p+16)&7;
        if(t==3&&W(p+38)==2&&h>10&&h<=100&&w>=12&&x>=0&&y>=0&&x+w<=320&&y+h<=200){
            int thumb=W(L(p+18)+6);
            if(thumb<3||thumb>=h)thumb=5;
            float offset=(h-thumb)*W(L(p+34)+4)/65535.f;
            panel(d,x+4,y,w-8,h,0x061625);
            box(x+w/2-1,y+1,2,h-2,0xa0b9c9);
            for(int i=1;i<10;i++){
                box(x+6,y+i*h*.1,5,.55,brass);
                box(x+w-11,y+i*h*.1,5,.55,brass);
            }
            panel(d,x+5,y+offset,w-10,thumb,0xae7025);continue;
        }
        if(x<0||y<0||w<10||w>318||h<8||h>29||x+w>322||y+h>202||t==3)continue;
        if(onBridge&&y>=145)continue;
        if(port&&x==41&&w==69&&y>=134&&y<=182)continue;
        int fill=p==g->pressed?0x047674:t==4?0x07121b:0x174366;
        if(t!=4&&h==10&&w>200)continue;
        if(t==1&&p!=g->pressed&&(accounts||floors||market))fill=0x193da5;
        if(t==1&&p!=g->pressed&&((src[(y+h/2)*320+x+1]&0xffffff)==0xff0000))fill=0x9c2020;
        if(!full){
            box(x,y,w,h,fill);
            if(t==1&&x+w<309&&y>=180&&w>=38&&w<56&&x>120)
                box(x+w,y,MIN(320-x-w,7),h,rgb(0));
        }
        panel(d,x+.6,y+.5,w-1.2,h-1,fill);
        if(t==4&&L(p+34)&&L(L(p+34))){
            const char *entry=str(L(L(p+34)));label(entry,x+2,y+1,w-4,h-2,ivory);
            if(g->active==p)line(x+2+MIN(w-5,(int)strlen(entry)*6),y+2,x+2+MIN(w-5,(int)strlen(entry)*6),y+h-2,brass,.5);
        }else if(L(p+26)&&L(L(p+26)+12)){
            const char *text=str(localized(g,L(L(p+26)+12)));
            title(text,x+1,y+.3,w-2,h-.6,ivory);
        }
    }
    for(int j=1;j<=s->labelCount;j++)if(seen[j]){
        Label *l=s->labels+j-1;
        int x=l->x,y=l->y,w=l->w,h=l->h;
        if(x<0||y<0||x>=320||y>=200||w<2||h<2)continue;
        if(onBridge&&y>=145)continue;
        if(inSea&&x+w>=314&&y<3){
            if(l->color!=21){panel(d,257,.5,62,10,deep);title(l->text,258,1,60,9,ivory);}
            continue;
        }
        if(s->signVisible&&y<20){
            if(l->color==24)continue;
            if(!headerDrawn)panel(d,48,.5,224,20.5,deep);
            headerDrawn=1;
            title(l->text,52,y,216,8,ivory);
            continue;
        }
        if(port&&x<80&&y>95)continue;
        int inside=0,n=0;
        for(unsigned p=L(WINDOW+62);p&&n++<96;p=L(p)){
            int a=sx(p+4),b=sx(p+6),t=W(p+16)&7;
            if(x>=a-1&&x<a+W(p+8)&&y>=b-1&&y<b+W(p+10)&&
              (t==4||(L(p+26)&&L(L(p+26)+12)&&!(W(p+10)==10&&W(p+8)>200)))){inside=1;break;}
        }
        if(inside)continue;
        int color=ivory;
        int pq=c->cells[y*320+x].panel;
        if(pq&&pq<=s->panelCount&&(rgb(s->panels[pq-1].pen)&0xffffff)==0xffffff)color=0x151a21;
        if(!full&&!pq){
            int paper=c->cells[y*320+x].paper;
            box(x,y,w,h,rgb(paper));color=rgb(l->color);
        }
        if(ships&&((broker==BrokerOffers&&x==33)||(broker==BrokerHighTech&&x==233))){
            int width=x==33?100:83;
            panel(d,x-3,y-1,width,13,0x074f89);label(l->text,x,y,width-6,11,ivory);continue;
        }
        if(ships&&y>16&&(!pq||pq>MaxPanels||coverage[pq]<s->panels[pq-1].w*s->panels[pq-1].h/3))color=0x291e18;
        if(floors&&x>70&&y>=45&&w>30){
            panel(d,80,y-.65,196,14.8,0xa96a08);label(l->text,85,y,188,13,ivory);
        }else if(id==5&&x>=124&&y>=185){
            panel(d,124.5,189.5,194,9,0x163951);
            label(l->text,127,189.5,189,9,ivory);
        }else if(port&&x>=160&&y>=115&&strspn(l->text,"- ")==strlen(l->text)){
            line(163,y+4,303,y+4,brass,.5);
        }else label(l->text,x,y,w,h,color);
    }
}
#undef box
#undef edge
#undef label
#undef title
#undef line
#undef dot
#undef pic
