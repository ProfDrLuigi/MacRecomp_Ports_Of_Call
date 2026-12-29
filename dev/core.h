#ifndef LG_INTERNAL_H
#define LG_INTERNAL_H
#include "game.h"
#include <limits.h>
#include <stdio.h>
#include <string.h>
#define RAM_SIZE 0x1000000u
static inline void fail(Machine *m,const char *text){if(!m->fault[0])snprintf(m->fault,sizeof(m->fault),"$%06X: %s",(unsigned)m->pc,text);}
static inline uint32_t mask(int size) { return size==4 ? UINT32_MAX : size==2 ? 65535u : 255u; }
static inline int32_t sign(uint32_t value,int size) {
    // Explicit arithmetic avoids depending on unsigned-to-signed narrowing.
    if(size==1) return (int32_t)(value&127u)-(int32_t)(value&128u);
    if(size==2) return (int32_t)(value&32767u)-(int32_t)(value&32768u);
    return (int32_t)(value&INT32_MAX)-(int32_t)(value>>31)*INT32_MAX-(int32_t)(value>>31);
}
static inline void logic(Machine *m,uint32_t value,int size) {
    value &= mask(size); m->z=value==0; m->n=sign(value,size)<0; m->v=0; m->c=0;
}
static inline uint32_t add(Machine *m,uint32_t a,uint32_t b,int size,bool extend) {
    uint32_t mm=mask(size),aa=a&mm,bb=b&mm,bit=1u<<(size*8-1);
    bool oldz=m->z; uint64_t result=(uint64_t)aa+bb+(extend&&m->x);
    uint32_t out=(uint32_t)result&mm;
    m->c=result>mm; m->x=m->c; m->v=(~(aa^bb)&(aa^out)&bit)!=0;
    m->n=(out&bit)!=0; m->z=out==0&&(!extend||oldz); return out;
}
static inline uint32_t subtract(Machine *m,uint32_t a,uint32_t b,int size,bool compare,bool extend) {
    uint32_t mm=mask(size),aa=a&mm,bb=b&mm,carry=extend&&m->x,bit=1u<<(size*8-1);
    bool oldz=m->z; uint32_t out=(aa-bb-carry)&mm;
    m->c=(uint64_t)aa<(uint64_t)bb+carry; if(!compare)m->x=m->c;
    m->v=((aa^bb)&(aa^out)&bit)!=0; m->n=(out&bit)!=0;
    m->z=out==0&&(!extend||oldz); return out;
}
static inline bool condition(Machine *m,int cc) {
    switch(cc) {
    case 0:return true;case 1:return false;case 2:return !m->c&&!m->z;case 3:return m->c||m->z;
    case 4:return !m->c;case 5:return m->c;case 6:return !m->z;case 7:return m->z;
    case 8:return !m->v;case 9:return m->v;case 10:return !m->n;case 11:return m->n;
    case 12:return m->n==m->v;case 13:return m->n!=m->v;case 14:return !m->z&&m->n==m->v;
    default:return m->z||m->n!=m->v;
    }
}
static inline uint32_t status(Machine *m) { return (m->sr&0xffe0)|(m->x?16:0)|(m->n?8:0)|(m->z?4:0)|(m->v?2:0)|(m->c?1:0); }
static inline void set_status(Machine *m,uint32_t v) { m->sr=v&0xffe0; m->x=(v&16)!=0;m->n=(v&8)!=0;m->z=(v&4)!=0;m->v=(v&2)!=0;m->c=(v&1)!=0; }
static inline uint32_t raw_word(Machine *m,uint32_t a) { return a+1<RAM_SIZE ? (uint32_t)m->ram[a]<<8|m->ram[a+1] : 0; }
static inline uint32_t raw_long(Machine *m,uint32_t a) { return raw_word(m,a)<<16|raw_word(m,a+2); }

static inline uint32_t byte(Machine *m,int64_t a){uint32_t p=(uint32_t)a&0xffffff;if(p==0xdff006)return (m->beam++)&255;return m->ram[p];}
static inline uint32_t word(Machine *m,int64_t a){if(((uint32_t)a&0xffffff)==0xdff006)return ((m->beam++)&255)<<8;return byte(m,a)<<8|byte(m,a+1);}
static inline uint32_t longword(Machine *m,int64_t a){return word(m,a)<<16|word(m,a+2);}
static inline uint32_t read_mem(Machine *m,int64_t a,int size){return size==1?byte(m,a):size==2?word(m,a):longword(m,a);}
static inline void putByte(Machine *m,int64_t a,uint32_t value){m->ram[(uint32_t)a&0xffffff]=(uint8_t)value;}
static inline void putWord(Machine *m,int64_t a,uint32_t value){putByte(m,a,value>>8);putByte(m,a+1,value);}
static inline void putLong(Machine *m,int64_t a,uint32_t value){putWord(m,a,value>>16);putWord(m,a+2,value);}
static inline void write_mem(Machine *m,int64_t a,uint32_t v,int size){if(size==1)putByte(m,a,v);else if(size==2)putWord(m,a,v);else putLong(m,a,v);}
static inline void push(Machine *m,uint32_t v){m->r[15]-=4;putLong(m,m->r[15],v);}
static inline uint32_t pop(Machine *m){uint32_t v=longword(m,m->r[15]);m->r[15]+=4;return v;}
static inline void setRegister(Machine *m,int r,uint32_t v,int size){uint32_t maskv=mask(size);m->r[r]=(m->r[r]&~maskv)|(v&maskv);}
static inline uint32_t shift(Machine *m,uint32_t value,uint32_t count,int size,int kind){
    uint32_t mm=mask(size),high=1u<<(size*8-1);value&=mm;count&=63;bool oldx=m->x;m->c=false;m->v=false;
    for(uint32_t i=0;i<count;i++){uint32_t old=value;bool prevx=m->x;
        if(!(kind&1)){m->c=value&1;value>>=1;if(kind==0)value|=old&high;if(kind==4&&prevx)value|=high;if(kind==6&&m->c)value|=high;}
        else{m->c=(value&high)!=0;value=(value<<1)&mm;if(kind==5&&prevx)value|=1;if(kind==7&&m->c)value|=1;if(kind==1&&((old^value)&high))m->v=true;}
        if(kind<6)m->x=m->c;
    }
    if(!count&&(kind==4||kind==5))m->c=oldx;m->z=value==0;m->n=(value&high)!=0;return value;
}
static inline void divide(Machine *m,int r,uint32_t divisor,bool signed_division){
    if(!divisor){fail(m,"Division by zero");return;}
    if(signed_division){int64_t a=sign(m->r[r],4),b=sign(divisor,2);if(!b){fail(m,"Division by zero");return;}int64_t q=a/b,rem=a%b;
        if(q< -32768||q>32767){m->v=true;m->c=false;return;}m->r[r]=((uint32_t)rem<<16)|((uint32_t)q&65535);
    }else{uint32_t q=m->r[r]/divisor,rem=m->r[r]%divisor;if(q>65535){m->v=true;m->c=false;return;}m->r[r]=(rem<<16)|q;}
    logic(m,m->r[r],2);
}
typedef struct {int kind;int64_t address;uint32_t immediate;} Address;
static inline Address reg_addr(int r){return(Address){0,r,0};}
static inline Address memory(int64_t a){return(Address){1,(uint32_t)a,0};}
static inline Address immediate(uint32_t v){return(Address){2,0,v};}
static inline Address indirect(Machine *m,int r){return memory(m->r[r]);}
static inline Address post(Machine *m,int r,int size){uint32_t a=m->r[r];m->r[r]+=size==1&&r==15?2:size;return memory(a);}
static inline Address pre(Machine *m,int r,int size){m->r[r]-=size==1&&r==15?2:size;return memory(m->r[r]);}
static inline Address offset(Machine *m,int r,int32_t d){return memory(m->r[r]+(uint32_t)d);}
static inline Address indexed(Machine *m,int base,int index,bool lng,int32_t d){return memory((base>=0?m->r[base]:0)+(uint32_t)sign(m->r[index],lng?4:2)+(uint32_t)d);}
static inline uint32_t get(Machine *m,Address a,int size){return a.kind==0?m->r[a.address]&mask(size):a.kind==1?read_mem(m,a.address,size):a.kind==2?a.immediate&mask(size):status(m);}
static inline void put(Machine *m,Address a,uint32_t value,int size){if(a.kind==0)setRegister(m,(int)a.address,value,size);else if(a.kind==1)write_mem(m,a.address,value,size);else if(a.kind==3)set_status(m,value);}
static inline void moveMultiple(Machine *m,uint32_t bits,int64_t address,int size,bool load,int ar,bool pred,bool postinc){
    if(pred&&!load){for(int r=15;r>=0;r--)if(bits&(1u<<r)){address-=size;write_mem(m,address,m->r[r],size);}m->r[ar]=(uint32_t)address;}
    else{for(int r=0;r<16;r++)if(bits&(1u<<r)){if(load)m->r[r]=(uint32_t)sign(read_mem(m,address,size),size);else write_mem(m,address,m->r[r],size);address+=size;}if(postinc)m->r[ar]=(uint32_t)address;}
}

static inline void returnInterrupt(Machine *m){uint32_t sr=word(m,m->r[15]);m->r[15]+=2;set_status(m,sr);m->pc=pop(m);}
#endif
