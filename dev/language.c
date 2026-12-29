#include "os.h"

// 1.1 uses Latin-1 text. Keep it in the reserved area above the game heap
// so a longer translation can never overwrite the following instruction.
enum { TextBase=0xd00000, TextSize=128 };
static const struct {
    uint32_t source;
    char string[TextSize];
} german[]={
#include "language.inc"
};
static const size_t count=sizeof(german)/sizeof(*german);

void useGerman(Game *g){
    Machine *m=&g->cpu;
    if(!m->ram)return;
    for(size_t i=0;i<count;i++)
        memcpy(str(TextBase+i*TextSize),german[i].string,TextSize);
    g->german=true;
    strcpy(str(0x40f8e),"Viel Vergn\374gen bei Ports of Call.");
}

uint32_t localized(Game *g,uint32_t addr){
    if(!g->german||addr<CODE||addr>=0x50000)return addr;
    size_t lo=0,hi=count;
    while(lo<hi){
        size_t mid=(lo+hi)/2;
        if(german[mid].source<addr)lo=mid+1;
        else hi=mid;
    }
    if(lo<count&&german[lo].source==addr)return TextBase+lo*TextSize;
    return addr;
}
