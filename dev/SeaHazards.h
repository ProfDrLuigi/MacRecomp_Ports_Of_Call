#pragma once

// Offshore manoeuvres share the harbour bitmap, but the same pens now mean
// snow, rock or submerged sand. Use the actual collision contours instead
// of inferring the ground from pixels overwritten by the hull and gauges.
typedef enum { SeaIce, SeaReef, SeaShoal } SeaMaterial;
typedef struct { float x,y,dx,dy,invLength2; } SeaEdge;
typedef struct { SeaMaterial material; int count; SeaEdge edges[96]; } SeaField;

static uint32_t seaLayout(Machine *m,SeaMaterial *material){
    uint32_t p=L(A4+0x4456);
    if(!p||p>RAM_SIZE-96*4)return 0;
    // The original table contains two approaches to each of six fields.
    for(int i=0;i<12;i++){
        if(p==L(A4+0x2174+36*i)){
            *material=i<6?SeaIce:i<10?SeaReef:SeaShoal;
            return p;
        }
    }
    return 0;
}

static bool seaContours(Machine *m,uint32_t p,SeaField *field){
    int x0=-1,y0=0,px=-1,py=0;
    for(int i=0;i<96;i++,p+=4){
        int x=sx(p),y=sx(p+2);
        if(x==-1||x==-2){
            if(px!=x0||py!=y0)return false;
            if(x==-1)return field->count>0;
            x0=px=-1;
            continue;
        }
        if((unsigned)x>=WIDTH||(unsigned)y>=HEIGHT)return false;
        if(px<0){x0=x;y0=y;}
        else if(px!=x||py!=y){
            float dx=x-px,dy=y-py;
            field->edges[field->count++]=(SeaEdge){px+0.5f,py+0.5f,dx,dy,1.f/(dx*dx+dy*dy)};
        }
        px=x;py=y;
    }
    return false;
}

static inline float seaUnit(float f){return fminf(1,fmaxf(0,f));}
static inline float seaRamp(float t){t=seaUnit(t);return t*t*(3-2*t);}
static inline float seaLerp(float a,float b,float t){return a+(b-a)*t;}

// Even-odd fill also keeps the narrow inlets of the reefs open.
// Positive values are inside the collision boundary, in game pixels.
static float seaDistance(const SeaField *field,float x,float y){
    bool inside=false;
    float nearest=WIDTH*WIDTH+HEIGHT*HEIGHT;
    for(int i=0;i<field->count;i++){
        SeaEdge e=field->edges[i];
        float u=x-e.x,v=y-e.y;
        if((v<0)!=(v<e.dy) && u<e.dx*v/e.dy)inside=!inside;
        float t=seaUnit((e.dx*u+e.dy*v)*e.invLength2);
        u-=t*e.dx;v-=t*e.dy;
        nearest=fminf(nearest,u*u+v*v);
    }
    return inside?sqrtf(nearest):-sqrtf(nearest);
}

// A deterministic lattice keeps ridges, cracks and breakers in the same
// place from both approaches, without touching the simulation's RNG.
static inline float seaHash(int x,int y){
    uint32_t n=(uint32_t)x*0x9e3779b1u+(uint32_t)y*0x85ebca77u;
    n=(n^(n>>16))*0x7feb352du;
    n=(n^(n>>15))*0x846ca68bu;
    return (n^(n>>16))*(1.f/4294967296.f);
}
static inline float seaNoise(float x,float y){
    int i=floorf(x),j=floorf(y);
    float u=seaRamp(x-i),v=seaRamp(y-j);
    return seaLerp(seaLerp(seaHash(i,j),seaHash(i+1,j),u),
                   seaLerp(seaHash(i,j+1),seaHash(i+1,j+1),u),v);
}

// Distance to the two closest fractured blocks. Their difference goes
// to zero at a seam, leaving deep blue fissures and channels between rocks.
static float seaFracture(float x,float y){
    int ix=floorf(x),iy=floorf(y);
    float a=8,b=8;
    for(int j=iy-1;j<=iy+1;j++)for(int i=ix-1;i<=ix+1;i++){
        float dx=i+seaHash(i,j)-x,dy=j+seaHash(j,i+71)-y;
        float d=dx*dx+dy*dy;
        b=fminf(b,fmaxf(a,d));a=fminf(a,d);
    }
    return sqrtf(b)-sqrtf(a);
}

typedef struct {float distance,height,grain,detail;} SeaSample;
static SeaSample seaRelief(SeaMaterial kind,float x,float y,float d){
    if(d<-7)return (SeaSample){.distance=d};
    float grain=seaNoise(3.2f*x,3.8f*y)-0.5f;
    float detail=seaNoise(0.94f*x+0.38f*y,0.94f*y-0.38f*x)-0.5f;
    float n=seaNoise(0.23f*x,0.28f*y)-0.5f;
    float u=x+1.9f*n+0.54f*detail+0.16f*grain;
    float v=y+1.2f*seaNoise(x*0.36f,y*0.4f)+0.4f*detail;
    float h=0;
    if(kind==SeaIce){
        float snow=seaNoise(u*0.026f,v*0.03f);
        float cracks=seaFracture((u+v*0.4f)*0.043f,(v-u*0.49f)*0.031f);
        float crest=1-fabsf(2*seaNoise(u*0.049f,v*0.038f)-1);
        float shelf=fminf(4+snow*12+crest*6,1.9f*fmaxf(d,0)+n);
        float fissure=(1-seaRamp(cracks*19))*(0.6f+1.6f*snow);
        h=shelf+0.69f*n+0.17f*detail+0.05f*grain-fissure;
    }else if(kind==SeaReef){
        float rock=seaFracture(u*0.187f,v*0.245f);
        float strata=seaNoise(u*0.126f,v*0.18f);
        h=seaRamp(d/2.5f)*(0.28f+2.03f*seaRamp(rock*2.7f)+1.85f*n+1.82f*strata)
          +0.84f*detail+0.28f*grain;
    }else{
        float bars=seaNoise(0.052f*u,0.14f*v+0.026f*u);
        h=0.56f*seaNoise(0.035f*x,0.045f*y)+0.34f*bars+0.1f*n;
    }
    return (SeaSample){d,h,grain,detail};
}

typedef float SeaRGB __attribute__((ext_vector_type(3)));
static inline SeaRGB seaMix(SeaRGB a,SeaRGB b,float t){return a+(b-a)*seaUnit(t);}
static inline SeaRGB seaRGB(uint32_t c){return (SeaRGB){c&255,(c>>8)&255,(c>>16)&255};}

enum { ReliefScale=6, ReliefStride=WIDTH*ReliefScale+1, ReliefRows=HEIGHT*ReliefScale+1 };
static SeaRGB seaSurface(SeaMaterial kind,const SeaSample *s,SeaRGB sea){
    float d=s->distance;
    if(d<-7)return sea;
    float g=s->grain,f=s->detail;
    float spray=g*0.52f+f*0.84f;
    float wave=(sea.y-76)*0.66f+(sea.x-4)*0.28f;
    float shore=d+0.38f*spray;
    float shelf=seaRamp((d+6+2.6f*spray)/6);
    SeaRGB rim=seaMix(sea,(SeaRGB){22,185,187}+wave,0.64f*shelf);
    if(kind==SeaShoal){
        // The sand is below the waterline. Preserve the wave pattern right
        // across the bank and show a fine lip where it first becomes unsafe.
        float depth=seaRamp(d/8);
        float sand=seaRamp((s->height-0.18f)*1.95f);
        SeaRGB bank=seaMix((SeaRGB){30,169,161},(SeaRGB){247,216,143},sand*(0.66f+0.34f*depth));
        bank+=wave*0.84f+10*g+8*f;
        rim=seaMix(rim,bank,0.94f*seaRamp(2*shore+0.5f));
    }else if(d>-1){
        float dx=(s[1].height-s[-1].height)*(ReliefScale*0.5f);
        float dy=(s[ReliefStride].height-s[-ReliefStride].height)*(ReliefScale*0.5f);
        float light=(0.44f*dx+0.61f*dy+0.65f)/sqrtf(1+dx*dx+dy*dy);
        SeaRGB face;
        if(kind==SeaIce){
            float cap=seaRamp(s->height/13);
            float sun=seaRamp(0.39f+0.59f*light);
            face=seaMix((SeaRGB){12,89,151},(SeaRGB){130,209,246},0.22f+0.62f*sun+0.27f*cap);
            face=seaMix(face,(SeaRGB){248,252,255},0.06f+0.39f*cap+0.51f*sun);
            face+=11*light+7*f+5*g;
        }else{
            float top=seaRamp(s->height*0.277f);
            face=seaMix((SeaRGB){30,36,39},(SeaRGB){111,85,58},top);
            face+=seaRamp(light+0.1f)*(SeaRGB){106,99,87}*(0.30f+0.7f*top)+28*g;
        }
        rim=seaMix(rim,face,seaRamp(3*shore+0.5f));
    }
    float surf=kind==SeaReef?1.35f:kind==SeaIce?0.76f:0.54f;
    float foam=seaRamp(1.18f-fabsf(shore+0.13f+f*0.46f)/surf+0.83f*spray);
    return seaMix(rim,(SeaRGB){239,255,255},foam*(0.67f+0.46f*g));
}

// Build once per collision layout. Keep the 12x water texture at native
// resolution and sample the 6x relief lighting over it.
static bool renderSeaField(uint32_t *dst,Artwork water,const SeaField *field){
    enum { GridWidth=2*WIDTH+1, GridHeight=2*HEIGHT+1 };
    float *grid=malloc(GridWidth*GridHeight*sizeof(*grid));
    SeaSample *relief=malloc(ReliefStride*ReliefRows*sizeof(*relief));
    if(!grid||!relief){free(grid);free(relief);return false;}
    dispatch_queue_t queue=dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0);
    dispatch_apply(GridHeight,queue,^(size_t j){
        for(int i=0;i<GridWidth;i++)grid[j*GridWidth+i]=seaDistance(field,i*0.5f,j*0.5f);
    });
    dispatch_apply(ReliefRows,queue,^(size_t j){
        float y=(float)j/ReliefScale;
        int row=MIN(GridHeight-2,(int)(2*y));
        for(int i=0;i<ReliefStride;i++){
            float x=(float)i/ReliefScale;
            int col=MIN(GridWidth-2,(int)(2*x));
            const float *p=grid+row*GridWidth+col;
            float d=seaLerp(seaLerp(p[0],p[1],2*x-col),
                            seaLerp(p[GridWidth],p[GridWidth+1],2*x-col),2*y-row);
            relief[j*ReliefStride+i]=seaRelief(field->material,x,y,d);
        }
    });
    free(grid);
    int w=water.width*HDScale,h=water.height*HDScale;
    dispatch_apply(HDHeight,queue,^(size_t y){
        const uint32_t *sea=water.data+(y%h)*w;
        uint32_t *out=dst+y*HDWidth;
        const SeaSample *row=relief+MIN(ReliefRows-2,MAX(1,(int)y*ReliefScale/HDScale))*ReliefStride;
        for(int x=0;x<HDWidth;x++){
            const SeaSample *s=row+MIN(ReliefStride-2,MAX(1,x*ReliefScale/HDScale));
            uint32_t c=sea[x%w];
            if(s->distance<-7){out[x]=c;continue;}
            SeaRGB rgb=seaSurface(field->material,s,seaRGB(c));
            out[x]=rgba(fminf(255,fmaxf(0,rgb.x)),fminf(255,fmaxf(0,rgb.y)),fminf(255,fmaxf(0,rgb.z)));
        }
    });
    free(relief);
    return true;
}

// The goal is the same five-sided berth/exit marker as in Classic.
// Draw it behind the ship so crossing a side cannot erase the outline.
static void drawManoeuvreGoal(CGContextRef ctx,Machine *m){
    int x0=(int32_t)L(A4+0x4476),x1=L(A4+0x447a);
    int y0=L(A4+0x447e),y1=L(A4+0x4482);
    int angle=x0<0?180:L(A4+0x4486);
    x0=MAX(0,x0);
    if(x1<=x0||x1>=WIDTH||y0<0||y1<=y0||y1>=HEIGHT||angle<0||angle>=360||angle%90)return;
    CGFloat a=(x1-x0)*0.5,b=(y1-y0)*0.5;
    if(angle%180){CGFloat t=a;a=b;b=t;}
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,(x0+x1+1)*0.5,(y0+y1+1)*0.5);
    CGContextRotateCTM(ctx,angle*M_PI/180.);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    CGPoint corners[]={{-a,-b},{a-4,-b},{a,0},{a-4,b},{-a,b}};
    CGContextAddLines(ctx,corners,5);CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx,0.12,0.95,0.92,0.13);
    stroke(ctx,0x042e3c,1.66);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    CGContextAddLines(ctx,corners,5);CGContextClosePath(ctx);
    stroke(ctx,0x68fff4,0.94);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
}
