#include "scene.h"
#include <string.h>

// These legends are part of the picture data, not Intuition text. Draw the
// German captions with the disk font, leaving all interactive areas untouched.
static void legend(Game *g,uint8_t *rgba,int x,int y,int w,int h,const char *label,int font,unsigned paper,unsigned ink){
    Machine *m=&g->cpu;
    int length=0;
    for(const unsigned char *p=(const unsigned char *)label;*p;p++)
        length+=sx(L(font+44)+2*(*p-32));
    int start=x+(w-length)/2;
    int height=W(font+20);
    int top=y+(h-height)/2;
    for(int j=y;j<y+h;j++)for(int i=x;i<x+w;i++){
        uint8_t *dst=rgba+4*(j*WIDTH+i);
        dst[0]=paper>>16;dst[1]=paper>>8;dst[2]=paper;
    }
    for(const unsigned char *p=(const unsigned char *)label;*p;p++){
        int id=*p-32,loc=L(font+40)+4*id;
        int left=W(loc),width=W(loc+2);
        start+=sx(L(font+48)+2*id);
        for(int j=0;j<height;j++)for(int i=0;i<width;i++){
            int bit=left+i;
            if(start+i<x||start+i>=x+w||top+j<y||top+j>=y+h)continue;
            if(!(B(L(font+34)+j*W(font+38)+bit/8)&(128>>(bit&7))))continue;
            uint8_t *dst=rgba+4*((top+j)*WIDTH+start+i);
            dst[0]=ink>>16;dst[1]=ink>>8;dst[2]=ink;
        }
        start+=sx(L(font+44)+2*id);
    }
}
// The original counters leave only 33 and 22 pixels beside the digits.
// Use six-pixel condensed lettering here, with the same one-pixel shadow
// as the English artwork. Keep both counter bevels intact.
static void counterLegend(uint8_t *rgba,int x,int width,const char *const rows[6]){
    int start=x+(width-(int)strlen(rows[0]))/2;
    for(int y=185;y<=191;y++)for(int i=x;i<x+width;i++)
        memset(rgba+4*(y*WIDTH+i),0x77,3);
    for(int shadow=1;shadow>=0;shadow--)for(int j=0;j<6;j++){
        for(int i=0;rows[j][i];i++){
            if(rows[j][i]!='#')continue;
            int col=start+i+shadow;
            if(col<x+width)memset(rgba+4*((185+j+shadow)*WIDTH+col),shadow?0x33:0xff,3);
        }
    }
}

static const char *const weeks[6]={
    "#...# .##. .### #..# #### #...#",
    "#...# #..# #... #..# #... ##..#",
    "#...# #..# #... #### ###. #.#.#",
    "#.#.# #..# #... #..# #... #.#.#",
    "#.#.# #..# #... #..# #... #..##",
    ".#.#. .##. .### #..# #### #...#"
};
static const char *const years[6]={
    "..# .#. #.# ###. ###",
    "..# #.# #.# #..# #..",
    "..# #.# ### ###. ##.",
    "..# ### #.# #.#. #..",
    "#.# #.# #.# #..# #..",
    ".#. #.# #.# #..# ###"
};

// German year labels are wider than the English "Model" column. The
// underlying count survives in the tracked label even when its first
// pixels have been overwritten. Repaint only the two adjoining columns.
static void fleetColumns(Game *g,Canvas *c,uint8_t *rgba){
    for(int row=0;row<3;row++){
        int y=(int[]){76,121,151}[row];
        int year=c->cells[y*WIDTH+6].label;
        int count=c->cells[y*WIDTH+105].label;
        if(!year||!count)continue;
        Label *a=&g->scene->labels[year-1],*b=&g->scene->labels[count-1];
        if(a->x!=6||b->x!=81||a->y!=y||b->y!=y||strncmp(a->text,"Baujahr ",8))continue;
        legend(g,rgba,6,y,95,13,a->text,FONT13,0x99aa99,0xffffff);
        legend(g,rgba,101,y,69,13,b->text,FONT13,0x99aa99,0xffffff);
    }
}

void classicLegends(Game *g,uint8_t *rgba){
    if(!g->german)return;
    Machine *m=&g->cpu;
    Canvas *c=canvas(g,L(SCREEN+0x244));
    if(!c)return;
    int id=c->cells[10*WIDTH+10].picture-1;
    if(id==0){
        if(!L(WINDOW+62)||sx(L(WINDOW+62)+6)!=51){
            legend(g,rgba,254,48,60,11,"GLOBUS",FONT8,0x999999,0xffffff);
            legend(g,rgba,256,91,57,11,"B\334RO",FONT8,0x999999,0xffffff);
        }
        legend(g,rgba,256,132,57,9,"SCHIFFS-",FONT7,0x999999,0xffffff);
        legend(g,rgba,256,141,57,8,"MAKLER",FONT7,0x999999,0xffffff);
        legend(g,rgba,83,154,163,10,"SIMULATIONSZEIT",FONT8,0x777777,0xffff88);
        counterLegend(rgba,165,33,weeks);
        counterLegend(rgba,225,22,years);
        bool running=rgba[4*(168*WIDTH+19)]>128;
        legend(g,rgba,14,166,51,27,running?"STOPP":"START",FONT13,running?0xff1100:0x008800,0xffffff);
    }else if(id==-1&&g->colors[0]==0x452&&g->colors[2]==0x9a9){
        fleetColumns(g,c,rgba);
    }else if(c->cells[110*WIDTH+140].picture==36){
        legend(g,rgba,41,108,70,23,"BEFEHLE",FONT8,0xffffff,0x000000);
        const char *names[]={"REPARATUR","TANKEN","CHARTER","AUFLEGEN","LADEN"};
        for(int i=0;i<5;i++)legend(g,rgba,41,134+i*12,69,9,names[i],FONT7,0xffffff,0x000000);
    }else if(id==1){
        legend(g,rgba,16,29,158,15,"Bitte tanken",FONT13,0x776655,0xffffff);
        legend(g,rgba,169,126,145,15,"Bunker-C-\326l",FONT8,0xaa9988,0xffffff);
        legend(g,rgba,169,142,145,15,"0,9 bis 1,08 g/cm\263",FONT8,0xaa9988,0xffffff);
        legend(g,rgba,169,158,145,15,"bei 15\260 C",FONT8,0xaa9988,0xffffff);
    }else if(id==7){
        legend(g,rgba,54,164,37,11,"Tage",FONT8,0x774433,0xffffff);
        legend(g,rgba,155,164,37,11,"Tage",FONT8,0x774433,0xffffff);
        legend(g,rgba,257,164,43,11,"Heute",FONT8,0x774433,0xffffff);
    }else if(id==8&&c->cells[199*WIDTH+319].picture==9){
        legend(g,rgba,0,2,320,31,"Entwickelt von",FONT13,0x997766,0xffff88);
        legend(g,rgba,0,174,320,13,"Weitere Grafiken von R. E. La Barre",FONT8,0x997766,0xffff88);
        legend(g,rgba,0,187,320,12,"und J. D. Sachs",FONT8,0x997766,0xffff88);
    }
}
