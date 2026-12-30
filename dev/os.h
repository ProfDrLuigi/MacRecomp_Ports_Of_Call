#pragma once
#include "core.h"
#include <stdlib.h>
#include <time.h>
#include <dirent.h>
#include <sys/stat.h>
#include <strings.h>
#include <limits.h>
#define EXEC 0xe01000
#define DOS 0xe02000
#define GFX 0xe03000
#define INTUITION 0xe04000
#define DISKFONT 0xe05000
#define ICON 0xe06000
#define TIMER 0xe07000
#define AUDIO 0xe08000
#define PROCESS 0x60000
#define CLI 0x61000
#define SCREEN 0x62000
#define WINDOW 0x63000
#define PORT 0x64000
#define MESSAGE 0x65000
#define TOPAZ 0x66000
#define FONT8 0x67000
#define FONT7 0x68000
#define FONT13 0x69000
#define DATA 0x40000
#define CODE 0x10000
#define A4 0x47ffe
#define WIDTH 320
#define HEIGHT 200
#define D(i) m->r[i]
#define A(i) m->r[8+i]
#define B(a) byte(m,a)
#define W(a) word(m,a)
#define L(a) longword(m,a)
#define WB(a,v) putByte(m,a,v)
#define WW(a,v) putWord(m,a,v)
#define WL(a,v) putLong(m,a,v)
#define sx(a) sign(W(a),2)
#define str(a) ((char*)m->ram+((a)&0xffffff))
typedef struct {uint32_t addr,len;bool free;} Allocation;
typedef struct {unsigned type,code,gadget,qualifier;int x,y;} Event;
typedef struct {
    uint32_t request,source,length,cycles;
    double phase,rate;
    float volume;
    bool running;
} Voice;
typedef struct {
    Machine cpu;
    struct Scene *scene;
    char resource[PATH_MAX],save[PATH_MAX];
    FILE *files[64];
    Allocation allocations[1024];
    int allocCount;
    unsigned ioError,now,delay,frame;
    int x,y,buttons,elapsed;
    Event events[256];
    int readIndex,writeIndex;
    uint16_t colors[32];
    int trace;
    bool ended,show,wait,german,replaceNumber;
    uint32_t lastCall;
    uint32_t trapHistory[32];
    int trapIndex;
    uint32_t pointCount;
    int points[256][2];
    uint32_t bitmap,screenPort,active,pressed,pointer,menu;
    uint32_t request,requestYes,requestNo;
    bool requestPending;
    DIR *dir;
    char directory[PATH_MAX];
    unsigned menuEnabled;
    int pointerWidth,pointerHeight,offsetX,offsetY;
    Voice voices[4];
    float samples[960];
} Game;
uint32_t allocate(Game *g,unsigned n);
void release(Game *g,uint32_t addr);
void graphics(Game *g,unsigned fn);
void intuition(Game *g,unsigned fn);
void input(Game *g,unsigned type,unsigned code,unsigned gadget,unsigned qualifier);
void initGame(Game *g,const char *resource,const char *save);
void useGerman(Game *g);
uint32_t localized(Game *g,uint32_t addr);
void tick(Game *g);
void disposeGame(Game *g);
void drawFrame(Game *g,uint8_t *pixels);
void setMouse(Game *g,int x,int y,int buttons);
void key(Game *g,int code,int qualifier);
void typed(Game *g,int ch);
void menuCommand(Game *g,int index);
void respond(Game *g,bool accept);
