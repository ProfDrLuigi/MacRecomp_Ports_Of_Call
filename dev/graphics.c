#include "scene.h"
#include <sys/param.h>
static void initBitmap(Machine *m,uint32_t p,int depth,int width,int height) {
    WW(p,((width+15)/16)*2);WW(p+2,height);WB(p+4,0);WB(p+5,depth);WW(p+6,0);
}
static void initPort(Machine *m,uint32_t p) {
    memset(str(p),0,100);
    WB(p+24,255);WB(p+25,1);WB(p+26,0);WB(p+27,1);WB(p+28,1);
    WW(p+34,0xffff);
    WL(p+52,TOPAZ);WB(p+57,8);WB(p+58,8);WB(p+59,6);
}
static void paint(Machine *m,uint32_t rp,int x,int y,int pen) {
    uint32_t bm=L(rp+4),mask=B(rp+24);
    if(B(rp+28)&2) pen=pixel(m,bm,x,y)^mask;
    put_pixel(m,bm,x,y,pen,mask);
}
// The RastPort stores a 16-pixel-wide area pattern. A negative AreaPtSz
// selects a separate bit pattern for each plane. In the ports the low
// plane is clear, so a fill with pen 255 produces quay pen 30, not 31.
static void areaPixel(Machine *m,uint32_t rp,int x,int y,bool edge){
    if(edge&&(W(rp+32)&8)){
        paint(m,rp,x,y,B(rp+27));
        return;
    }
    unsigned pattern=L(rp+8),fg=B(rp+25);
    int power=(int8_t)B(rp+29);
    if(!pattern||power < -8||power>8){
        paint(m,rp,x,y,fg);
        return;
    }
    unsigned height=1u<<abs(power),row=(unsigned)y&(height-1);
    unsigned bit=0x8000u>>(x&15),bits=0;
    if(power<0){
        int depth=MIN(8,B(L(rp+4)+5));
        for(int p=0;p<depth;p++)
            if(W(pattern+2*(row+p*height))&bit)bits|=1u<<p;
    }else if(W(pattern+2*row)&bit)bits=255;
    unsigned mode=B(rp+28);
    if(mode&4)bits^=255;
    unsigned mask=B(rp+24),bg=B(rp+26);
    if(!(mode&1))mask&=bits;
    unsigned pen=(fg&bits)|(bg&~bits);
    if(mode&2)pen=pixel(m,L(rp+4),x,y)^(mask&bits);
    put_pixel(m,L(rp+4),x,y,pen,mask);
}
static void line(Machine *m,uint32_t rp,int x,int y,int x1,int y1,bool areaEdge) {
    int dx=abs(x1-x),sx=x<x1?1:-1,dy=-abs(y1-y),sy=y<y1?1:-1,err=dx+dy;
    for(;;){
        if(areaEdge)areaPixel(m,rp,x,y,true);
        else paint(m,rp,x,y,B(rp+25));
        if(x==x1&&y==y1)break;
        int e=err*2;
        if(e>=dy){err+=dy;x+=sx;}if(e<=dx){err+=dx;y+=sy;}
    }
}
static void area(Game *g,uint32_t rp) {
    Machine *m=&g->cpu;
    int count=g->pointCount;
    if(count<3)return;
    for(int y=0;y<HEIGHT;y++) {
        int hits[256],n=0;
        for(int i=0,j=count-1;i<count;j=i++){
            int y1=g->points[i][1],y2=g->points[j][1];
            if((y1>y)==(y2>y))continue;
            int x1=g->points[i][0],x2=g->points[j][0];
            int x=x1+(x2-x1)*(y-y1)/(y2-y1);
            int k=n++;
            while(k>0&&hits[k-1]>x){hits[k]=hits[k-1];k--;}
            hits[k]=x;
        }
        for(int k=0;k+1<n;k+=2)for(int x=hits[k];x<=hits[k+1];x++)areaPixel(m,rp,x,y,false);
    }
    for(int i=0;i<count;i++)line(m,rp,g->points[i][0],g->points[i][1],g->points[(i+1)%count][0],g->points[(i+1)%count][1],true);
    g->pointCount=0;
}
// The harbour title requests topaz.font at 9 points, a 10-pixel cell.
// Use the bundled 8-pixel Topaz strike with a wider middle and bearing.
// IntuiTextLength and PrintIText must agree for right-aligned captions.
static unsigned textFont(Machine *m,unsigned attr,unsigned fallback){
    if(!attr)return fallback?fallback:TOPAZ;
    switch(W(attr+4)){
        case 13:return FONT13;
        case 9:return TOPAZ;
        case 7:return FONT7;
        default:return FONT8;
    }
}
static int textAdvance(Machine *m,unsigned font,unsigned attr,int index){
    if(font==TOPAZ&&attr&&W(attr+4)==9)return 10;
    unsigned space=L(font+44);
    return space?sx(space+2*index):W(font+24);
}
static void text(Game *g,uint32_t rp,uint32_t it,int ox,int oy) {
    Machine *m=&g->cpu;
    while(it){
        int x=ox+sx(it+4),y=oy+sx(it+6);
        unsigned attr=L(it+8),font=textFont(m,attr,L(rp+52));
        unsigned data=L(font+34),loc=L(font+40),kern=L(font+48);
        int height=W(font+20),stride=W(font+38);
        int low=B(font+32),high=B(font+33);
        int leftEdge=x;
        uint32_t lineStart=localized(g,L(it+12));
        for(unsigned p=lineStart;p&&B(p);p++){
            int index=B(p)-low;
            if(index<0||index>high-low)index=high-low+1;
            int left=W(loc+index*4),width=W(loc+index*4+2);
            int advance=textAdvance(m,font,attr,index);
            int widen=font==TOPAZ&&advance==10&&width==8;
            x+=kern?sx(kern+index*2):0;
            for(int j=0;j<height;j++)for(int k=0;k<width+widen;k++){
                int bit=left+k-(widen&&k>=4);
                bool on=B(data+j*stride+bit/8)&(128>>(bit&7));
                if(on||B(it+2)==1)put_pixel(m,L(rp+4),x+k,y+j,B(it+(on?0:1)),B(rp+24));
            }
            x+=advance;
        }
        if(lineStart)trackLabel(g,L(rp+4),leftEdge,y,x-leftEdge,height,B(it),str(lineStart));
        it=L(it+16);
    }
}
static void flood(Machine *m,uint32_t rp,int x,int y,int mode) {
    if(x<0||x>=WIDTH||y<0||y>=HEIGHT)return;
    uint32_t bm=L(rp+4),start=pixel(m,bm,x,y),pen=B(rp+25);
    uint8_t seen[WIDTH*HEIGHT]={0};
    uint16_t queue[WIDTH*HEIGHT];
    int head=0,tail=0;
    queue[tail++]=y*WIDTH+x;
    seen[y*WIDTH+x]=1;
    while(head<tail){
        int p=queue[head++],px=p%WIDTH,py=p/WIDTH;
        int color=pixel(m,bm,px,py);
        if(mode?color!=start:color==B(rp+27))continue;
        paint(m,rp,px,py,pen);
        int neighbors[]={p-1,p+1,p-WIDTH,p+WIDTH};
        for(int i=0;i<4;i++){
            int next=neighbors[i];
            if(next<0||next>=WIDTH*HEIGHT||(i==0&&px==0)||(i==1&&px==WIDTH-1)||seen[next])continue;
            seen[next]=1;queue[tail++]=next;
        }
    }
}
void graphics(Game *g,unsigned fn) {
    Machine *m=&g->cpu;
    unsigned a=A(0),rp=A(1),bm=L(rp+4);
    int x=sign(D(0),2),y=sign(D(1),2),x1=sign(D(2),2),y1=sign(D(3),2);
    if(g->trace>=2)fprintf(stderr,"gfx %u $%x $%x %d %d %d %d %d %d %x %x\n",fn,a,rp,x,y,x1,y1,D(4),D(5),D(6),B(rp+24));
    switch(fn) {
    case 36:
        if(g->scene&&a>=0x40d4a&&a<=0x40d76&&D(4)==16&&D(5)==11&&g->scene->harbourCount<32){
            Harbour *port=&g->scene->harbours[g->scene->harbourCount++];
            *port=(Harbour){x1,y1,8+(a-0x40d4a)/22};
        }
        for(int j=0;j<(int)D(5);j++)for(int k=0;k<(int)D(4);k++){
            int bit=k+x;
            bool on=B(a+j*y+bit/8)&(128>>(bit&7));
            if(on||B(rp+28)==1)paint(m,rp,x1+k,y1+j,B(rp+(on?25:26)));
        }
        break;
    case 66:WL(rp+52,a);WB(rp+57,W(a+20));WB(rp+58,W(a+24));WB(rp+59,W(a+26));break;
    case 78:case 228:case 282:case 468:break;
    case 192:for(int i=0;i<32&&i<x;i++)g->colors[i]=W(rp+2*i);break;
    case 198:initPort(m,rp);break;
    case 234:
        clearLayer(g,bm);
        for(int i=0;i<B(bm+5);i++){
            uint32_t addr=L(bm+8+4*i);
            if(addr)memset(str(addr),x&(1<<i)?255:0,W(bm)*W(bm+2));
        }
        break;
    case 240:
        if(g->scene&&L(A(7))==0x159ea)captureVessel(g,B(rp+25));
        WW(rp+36,x);WW(rp+38,y);break;
    case 246:{
        uint32_t caller=L(A(7));
        // Home ports draw from the globe to the caption. The ship view
        // draws the same leader in the opposite direction as it turns.
        if(caller==0x14942||caller==0x1497c)
            captureGlobeMarker(g,sx(rp+36),sx(rp+38),x,y,true);
        else if(caller==0x13a58)
            captureGlobeMarker(g,x,y,sx(rp+36),sx(rp+38),false);
        // Only the visible sweep uses pen 8 on the screen. The same
        // routine clears old rays and updates an offscreen contact mask.
        if(g->scene&&caller==0x20b3c&&rp==L(A4+0x43e2)&&B(rp+25)==8){
            g->scene->radarDX=x-sx(rp+36);
            g->scene->radarDY=y-sx(rp+38);
        }
        if(g->scene&&caller==0x2a770)g->scene->rudder=x;
        if(g->scene&&caller==0x2a818)g->scene->throttle=y;
        if(g->scene&&caller==0x2a88c)g->scene->speed=y;
        if(g->scene&&caller==0x1aa16)g->scene->liftOpening=MAX(0,MIN(23,x-166));
        line(m,rp,sx(rp+36),sx(rp+38),x,y,false);WW(rp+36,x);WW(rp+38,y);break;
    }
    case 252:g->pointCount=0;
    case 258:
        if(g->pointCount<256){g->points[g->pointCount][0]=x;g->points[g->pointCount++][1]=y;}
        D(0)=0;break;
    case 264:
        // The docking view draws a pentagon with its tip at the bow.
        if(g->scene&&L(A(7))==0x2896a&&g->pointCount==5&&B(rp+25)==2){
            captureManoeuvre(g);
        }
        area(g,rp);D(0)=0;break;
    case 270:case 402:g->wait=true;break;
    case 288:if(x>=0&&x<32)g->colors[x]=(y<<8)|(x1<<4)|y1;break;
    case 306:
        fillPanel(g,bm,x,y,x1-x+1,y1-y+1,B(rp+25));
        for(int j=y;j<=y1;j++)for(int k=x;k<=x1;k++)
            areaPixel(m,rp,k,j,j==y||j==y1||k==x||k==x1);
        break;
    case 318:D(0)=pixel(m,bm,x,y);break;
    case 324:
        if(g->scene&&L(A(7))==0x1a8e6)g->scene->liftFloor=MAX(0,MIN(6,(184-x)/6));
        paint(m,rp,x,y,B(rp+25));D(0)=0;break;
    case 330:flood(m,rp,x,y,x1);D(0)=1;break;
    case 336:
        for(int i=0;i<x;i++){
            int v=sx(a+4*i),w=sx(a+4*i+2);
            line(m,rp,sx(rp+36),sx(rp+38),v,w,false);
            WW(rp+36,v);WW(rp+38,w);
        }
        break;
    case 342:WB(rp+25,x);break;
    case 348:WB(rp+26,x);break;
    case 354:WB(rp+28,x);break;
    case 390:initBitmap(m,a,x,y,x1);break;
    case 492:D(0)=allocate(g,((x+15)/16)*2*y);break;
    case 498:release(g,a);break;
    case 552:
        if(g->scene&&x==6&&y==18&&D(4)==245&&D(5)==128)g->scene->vesselCount=g->scene->harbourCount=0;
        if(x==2&&y==0&&D(4)==198&&D(5)==200&&D(6)==0xc0&&L(a+4)==A4+0x4596)
            captureGlobe(g,L(a+4));
        bitmap_blit(m,L(a+4),x,y,bm,x1,y1,D(4),D(5),D(6),B(rp+24));
        if(!m->fault[0])copyLayer(g,L(a+4),x,y,bm,x1,y1,D(4),D(5),D(6));
        break;
    case 636:{
        int stride=W(a);
        for(int j=0;j<(int)D(5);j++)for(int k=0;k<(int)D(4);k++){
            int u=x+k, v=y+j;
            bool mask=B(A(2)+v*stride+u/8)&(128>>(u&7));
            unsigned src=pixel(m,a,u,v),dest=pixel(m,bm,x1+k,y1+j),value=0;
            for(int i=0;i<B(bm+5);i++){
                int bit=(mask<<2)|(((src>>i)&1)<<1)|((dest>>i)&1);
                value|=((D(6)>>bit)&1)<<i;
            }
            put_pixel(m,bm,x1+k,y1+j,value,B(rp+24));
        }
        break;
    }
    default:fail(m,"Graphics-Aufruf");break;
    }
}
static void editField(Game *g,uint32_t p) {
    Machine *m=&g->cpu;
    int x=sx(p+4),y=sx(p+6),w=W(p+8),h=W(p+10);
    uint32_t si=L(p+34),buf=L(si);
    int len=strlen(str(buf)),cursor=W(si+8);
    int fg=g->active==p?1:2;
    int bg=g->active==p&&g->replaceNumber?25:24;
    for(int j=0;j<h;j++)for(int k=0;k<w;k++)
        put_pixel(m,g->bitmap,x+k,y+j,(j==0||k==0)?25:(j==h-1||k==w-1)?26:bg,255);
    int index=0,base=x+3;
    unsigned font=FONT8;
    for(int k=0;k<=len;k++){
        if(g->active==p&&!g->replaceNumber&&k==cursor)
            for(int j=2;j<h-2;j++)put_pixel(m,g->bitmap,base,y+j,1,255);
        if(k==len)break;
        index=B(buf+k)-32;
        if(index<0||index>=224)index=224;
        uint32_t loc=L(font+40)+4*index;
        int left=W(loc),width=W(loc+2),stride=W(font+38);
        base+=sx(L(font+48)+index*2);
        for(int j=0;j<8;j++)for(int i=0;i<width;i++){
            int bit=left+i;
            if(B(L(font+34)+j*stride+bit/8)&(128>>(bit&7)))
                put_pixel(m,g->bitmap,base+i,y+2+j,fg,255);
        }
        base+=sx(L(font+44)+2*index);
        if(base>x+w-3)break;
    }
    eraseLabels(g,g->bitmap,x,y,w,h);
    if(len)trackLabel(g,g->bitmap,x+3,y+2,base-x-3,8,fg,str(buf));
    WW(si+16,len);
}
static void focusField(Game *g,uint32_t p){
    Machine *m=&g->cpu;
    if(g->active&&g->active!=p){
        uint32_t old=g->active;
        g->active=0;
        editField(g,old);
    }
    uint32_t si=L(p+34);
    g->replaceNumber=(W(p+14)&0x800)&&B(L(si));
    if(g->replaceNumber)WW(si+8,strlen(str(L(si))));
    g->active=p;
    editField(g,p);
}
void intuition(Game *g,unsigned fn) {
    Machine *m=&g->cpu;
    unsigned a=A(0),p=A(1);
    switch(fn) {
    case 198:{
        g->bitmap=SCREEN+0xb8;g->screenPort=SCREEN+0x54;
        WW(SCREEN+12,WIDTH);WW(SCREEN+14,HEIGHT);
        initBitmap(m,g->bitmap,5,WIDTH,HEIGHT);
        for(int i=0;i<5;i++)WL(g->bitmap+8+i*4,allocate(g,8000));
        initPort(m,g->screenPort);
        WL(g->screenPort+4,g->bitmap);
        WL(SCREEN+0x28,TOPAZ);
        WL(SCREEN+0x2c+4,SCREEN+0x200);
        WL(SCREEN+0x2c+0x24,SCREEN+0x240);
        WL(SCREEN+0x240+4,g->bitmap);
        D(0)=SCREEN;
        break;
    }
    case 204:
        WL(WINDOW+46,SCREEN);WL(WINDOW+50,g->screenPort);WL(WINDOW+86,PORT);
        WW(WINDOW+8,WIDTH);WW(WINDOW+10,HEIGHT);
        WL(WINDOW+82,L(a+10));WL(WINDOW+32,L(a+18));
        D(0)=WINDOW;break;
    case 300:D(0)=SCREEN+0x2c;break;
    case 84:WL(a,g->now/1000);WL(p,(g->now%1000)*1000);break;
    case 216:text(g,a,p,sign(D(0),2),sign(D(1),2));break;
    case 330:{
        uint32_t attr=L(a+8);
        unsigned font=textFont(m,attr,TOPAZ);
        D(0)=0;
        for(unsigned j=localized(g,L(a+12));j&&B(j);j++) {
            int k=B(j)-B(font+32);
            if(k<0||k>B(font+33)-B(font+32))k=B(font+33)-B(font+32)+1;
            D(0)+=textAdvance(m,font,attr,k);
        }
        break;
    }
    case 150:WL(a+82,D(0));D(0)=1;break;
    case 42: {
        uint32_t first=L(WINDOW+62);
        WL(p,first);WL(WINDOW+62,p);D(0)=0;
        break;
    }
    case 228:case 444:{
        uint32_t link=WINDOW+62;
        for(int i=0;i<80&&L(link);i++){
            if(L(link)==p){
                int count=fn==228?1:sign(D(0),2);
                while(p&&count){
                    uint32_t next=L(p);WL(p,0);
                    if(g->active==p){g->active=0;g->replaceNumber=false;}
                    if(g->pressed==p)g->pressed=0;
                    p=next;count--;
                }
                WL(link,p);break;
            }
            link=L(link);
        }
        D(0)=0;break;
    }
    case 222:case 432:{
        for(int i=0;i<64&&a;i++){
            if((W(a+16)&7)==4)editField(g,a);
            else if(W(a+16)==1) {
                unsigned label=L(a+26);
                text(g,g->screenPort,label,sx(a+4),sx(a+6));
                if(W(a+38)==30401||W(a+38)==30402){
                    int x=sx(a+4),y=sx(a+6),w=W(a+8),h=W(a+10);
                    for(int i=0;i<w;i++)for(int j=0;j<h;j++)put_pixel(m,g->bitmap,x+i,y+j,(i==0||j==0)?1:(i==w-1||j==h-1)?2:3,255);
                    text(g,g->screenPort,label,x,y);
                }
            }
            if(fn==432&&i+1==D(0))break;
            a=L(a);
        }
        break;
    }
    case 54:g->menu=0;WL(WINDOW+28,0);break;
    case 60:g->pointer=0;break;
    case 66:case 72:case 78:case 210:break;
    case 174:WW(a+12,W(a+12)|0x100);break;
    case 186:WW(a+12,W(a+12)&~0x100);break;
    case 180:g->menuEnabled&=~(1u<<(D(0)>>5&15));break;
    case 192:g->menuEnabled|=1u<<(D(0)>>5&15);break;
    case 252:case 282:case 378:case 390:D(0)=1;break;
    case 264:g->menu=p;WL(WINDOW+28,p);D(0)=1;break;
    case 270:g->pointer=p;g->pointerHeight=D(0);g->pointerWidth=D(1);g->offsetX=sign(D(2),2);g->offsetY=sign(D(3),2);break;
    case 462:
        focusField(g,a);D(0)=1;break;
    case 348:
        g->request=localized(g,L(p+12));
        g->requestYes=localized(g,L(A(2)+12));g->requestNo=localized(g,L(A(3)+12));
        g->requestPending=true;g->wait=true;break;
    default:fail(m,"Intuition-Aufruf");break;
    }
}
void input(Game *g,unsigned type,unsigned code,unsigned gadget,unsigned qualifier){
    if(g->writeIndex-g->readIndex>=255)return;
    g->events[g->writeIndex++%256]=(Event){type,code,gadget,qualifier,g->x,g->y};
}
static void slider(Game *g,uint32_t p,int y){
    Machine *m=&g->cpu;
    int x=sx(p+4),top=sx(p+6),height=W(p+10),width=W(p+8);
    int thumb=W(L(p+18)+6);
    if(thumb<3||thumb>=height)thumb=5;
    int segment=height-thumb;
    int t=y-top-thumb/2;
    if(t<0)t=0;
    if(t>segment)t=segment;
    uint32_t info=L(p+34);
    WW(info+4,t*65535/segment);
    if(W(p+38)==2){
        int left=x+(width-32)/2;
        for(int j=0;j<height;j++)for(int i=0;i<32;i++)
            put_pixel(m,g->bitmap,left+i,top+j,j>=t&&j<t+thumb?1:14,255);
    }
}
void setMouse(Game *g,int x,int y,int buttons) {
    Machine *m=&g->cpu;
    g->x=x;g->y=y;
    WW(WINDOW+12,y);WW(WINDOW+14,x);WW(SCREEN+16,y);WW(SCREEN+18,x);
    if(buttons&&g->pressed&&(W(g->pressed+16)&7)==3&&g->buttons)slider(g,g->pressed,y);
    if(buttons!=g->buttons){
        uint32_t gadget=0,first=L(WINDOW+62);
        // A requester may leave the form's OK/Cancel gadgets in the list.
        bool modal=first&&W(first+38)==301;
        for(uint32_t p=first;p;p=L(p)){
            if(modal&&p!=first&&W(p+38)!=300)break;
            if(!(W(p+12)&0x100)&&x>=sx(p+4)&&x<sx(p+4)+W(p+8)&&y>=sx(p+6)&&y<sx(p+6)+W(p+10)){
                gadget=p;break;
            }
        }
        // Release belongs to the original control. A slider keeps capture
        // outside its track, whereas leaving a button cancels that click.
        if(!buttons){
            uint32_t pressed=g->pressed;
            g->pressed=0;
            if(pressed&&(W(pressed+16)&7)==3)gadget=pressed;
            else if(gadget!=pressed&&(gadget||pressed)){
                g->buttons=0;
                if(!pressed&&!modal)input(g,8,0xe8,0,0);
                return;
            }
        }
        if(gadget&&(W(gadget+16)&7)==4){
            if(buttons){
                g->pressed=gadget;
                focusField(g,gadget);
            }
        }
        else if(gadget){
            if(buttons)g->pressed=gadget;
            if((W(gadget+16)&7)==3)slider(g,gadget,y);
            if(W(gadget+14)&(buttons?1:2))input(g,buttons?0x20:0x40,0,gadget,0);
        }
        else if(!modal)input(g,8,0x68|(buttons?0:128),0,0);
    }
    g->buttons=buttons;
}
void typed(Game *g,int ch) {
    Machine *m=&g->cpu;
    uint32_t p=g->active;
    if(!p)return;
    uint32_t si=L(p+34),buf=L(si);
    int len=strlen(str(buf)),pos=W(si+8);
    if(pos>len)pos=len;
    bool numeric=(W(p+14)&0x800)!=0;
    // Keep the suggested value until the player actually types a number.
    // Return accepts it, arrow keys switch to ordinary insertion.
    if(g->replaceNumber&&numeric){
        if(ch==8||ch==127||ch=='-'||(ch>='0'&&ch<='9')){
            len=pos=0;
            WB(buf,0);
        }else if(ch!=13&&ch!=9&&ch!=0x100&&ch!=0x101)return;
        g->replaceNumber=false;
    }
    if(ch==13||ch==9){
        if(W(p+38)==30411){g->active=0;editField(g,p);input(g,0x20,0,0x4aa74,0);return;}
        g->active=0;editField(g,p);
        input(g,0x40,ch,p,0);
        return;
    }
    if(ch==8&&pos>0){memmove(str(buf+pos-1),str(buf+pos),len-pos+1);pos--;}
    if(ch==127&&pos<len)memmove(str(buf+pos),str(buf+pos+1),len-pos);
    if(ch==0x100&&pos>0)pos--;
    if(ch==0x101&&pos<len)pos++;
    // Intuition LONGINT gadgets have both a display buffer and a numeric
    // value. The game reads StringInfo.LongInt directly when OK is clicked.
    if(ch>=32&&ch<256&&ch!=127&&len+1<W(si+10)){
        if(numeric){
            if(ch=='-'){if(pos||B(buf)=='-')return;}
            else if(ch<'0'||ch>'9'||(!pos&&B(buf)=='-'))return;
        }
        memmove(str(buf+pos+1),str(buf+pos),len-pos+1);
        WB(buf+pos,ch);pos++;
    }
    if(numeric){
        long value=strtol(str(buf),NULL,10);
        WL(si+28,(uint32_t)MAX(INT32_MIN,MIN(INT32_MAX,value)));
    }
    WW(si+8,pos);
    editField(g,p);
}
void key(Game *g,int code,int q){input(g,0x400,code,0,q);}
void menuCommand(Game *g,int index){
    if(g->menu&&index>=0&&index<9&&(g->menuEnabled&(1u<<index)))input(g,0x100,index<<5,0,0);
}
void respond(Game *g,bool accept){g->requestPending=false;g->cpu.r[0]=accept?1:0;}
void drawFrame(Game *g,uint8_t *pixels){
    Machine *m=&g->cpu;
    if(!g->bitmap){memset(pixels,0,WIDTH*HEIGHT*4);return;}
    const Scene *scene=g->scene;
    if(!scene||!scene->signVisible){
        render(m,L(SCREEN+0x244),g->colors,pixels,WIDTH,HEIGHT);
        return;
    }
    // Only the two water ramps of the opening dock cycle more slowly.
    // Leave the emulated palette, hoist, text and 50 Hz game clock intact.
    uint16_t colors[32];
    memcpy(colors,g->colors,sizeof(colors));
    unsigned age=g->frame-scene->dockStart;
    for(int i=0;i<6;i++)colors[1+(i+age/8)%6]=scene->dockColors[i];
    for(int i=0;i<5;i++)colors[7+(i+age/12)%5]=scene->dockColors[6+i];
    render(m,L(SCREEN+0x244),colors,pixels,WIDTH,HEIGHT);

}
