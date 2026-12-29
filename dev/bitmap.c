#include "core.h"
#include <stdlib.h>
uint32_t pixel(Machine *m,uint32_t bitmap,int x,int y){
 int stride=word(m,bitmap),height=word(m,bitmap+2),depth=byte(m,bitmap+5);if(x<0||y<0||x>=stride*8||y>=height||depth>8)return 0;
 uint32_t value=0,bit=128u>>(x&7);for(int p=0;p<depth;p++){uint32_t address=longword(m,bitmap+8+p*4)+(uint32_t)(y*stride+x/8);if(byte(m,address)&bit)value|=1u<<p;}return value;
}
void put_pixel(Machine *m,uint32_t bitmap,int x,int y,uint32_t value,uint32_t plane_mask){
 int stride=word(m,bitmap),height=word(m,bitmap+2),depth=byte(m,bitmap+5);if(x<0||y<0||x>=stride*8||y>=height||depth>8)return;
 uint32_t bit=128u>>(x&7);for(int p=0;p<depth;p++)if(plane_mask&(1u<<p)){uint32_t address=longword(m,bitmap+8+p*4)+(uint32_t)(y*stride+x/8),old=byte(m,address);putByte(m,address,(value&(1u<<p))?old|bit:old&~bit);}
}
void bitmap_blit(Machine *m,uint32_t source,int sx,int sy,uint32_t target,int dx,int dy,int width,int height,uint32_t minterm,uint32_t plane_mask){
    if(width<0||height<0||width>640||height>512){fail(m,"Bitmap blit extent");return;}
    size_t count=(size_t)width*height;
    uint8_t *pixels=malloc(count?count:1);
    if(!pixels){fail(m,"Bitmap blit allocation");return;}
    for(int y=0;y<height;y++)for(int x=0;x<width;x++)
        pixels[y*width+x]=pixel(m,source,sx+x,sy+y);
    int depth=byte(m,target+5);
    if(depth>8){free(pixels);fail(m,"Invalid bitmap depth");return;}

    // Amiga blits run one plane at a time. A stencil can point several
    // planes at the same memory to OR all the source bits into one mask.
    // Read the last enabled write to that plane, including within a pixel.
    unsigned previous[8];
    for(int p=0;p<depth;p++){
        previous[p]=p;
        for(int q=0;q<p;q++){
            if((plane_mask&(1u<<q))&&longword(m,target+8+4*p)==longword(m,target+8+4*q))
                previous[p]=q;
        }
    }
    for(int y=0;y<height;y++)for(int x=0;x<width;x++){
        uint32_t src=pixels[y*width+x],dst=pixel(m,target,dx+x,dy+y);
        for(int p=0;p<depth;p++){
            unsigned index=4|(((src>>p)&1)<<1)|((dst>>previous[p])&1);
            dst=(dst&~(1u<<p))|(((minterm>>index)&1u)<<p);
        }
        put_pixel(m,target,dx+x,dy+y,dst,plane_mask);
    }
    free(pixels);
}
void render(Machine *m,uint32_t bitmap,const uint16_t *colors,uint8_t *rgba,int width,int height){
 for(int y=0;y<height;y++)for(int x=0;x<width;x++){uint32_t index=pixel(m,bitmap,x,y),color=colors[index&31],half=(index&32)?1:0;size_t at=(size_t)(y*width+x)*4;rgba[at]=(((color>>8)&15)>>half)*17;rgba[at+1]=(((color>>4)&15)>>half)*17;rgba[at+2]=((color&15)>>half)*17;rgba[at+3]=255;}
}
