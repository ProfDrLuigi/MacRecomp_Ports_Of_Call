#pragma once
#include "os.h"

// Associate each pixel with the picture it came from. A blit can move
// just one row or column, so the dimensions of the source cannot be inferred
// from the window. Keep this information even while playing in Classic.
enum { PixelCount=WIDTH*HEIGHT, GlobePicture=37, PictureCount=38, MaxLabels=512, MaxPanels=128 };
typedef struct {
    uint16_t uv, label, panel;
    uint8_t picture, original, paper, ink;
} Cell;
typedef struct {
    char text[128];
    int x,y,w,h;
    uint8_t color;
} Label;
typedef struct {int x,y,w,h;uint8_t pen;} Panel;
// The sinking sequence renders alternately into two bitmaps. Keep each
// bitmap's live sprites together so a mode switch can redraw it immediately.
enum { SinkingSprites=22, SinkingOcean=23, MaxAirBubbles=10 };
typedef struct { int x,y,w,h; } SeaSprite;
typedef struct {
    int ship; // 1..7, zero outside the cutscene
    SeaSprite hull;
    int podX,podY;
    int bubbleCount;
    SeaSprite bubbles[MaxAirBubbles];
} SinkingFrame;
typedef struct {
    uint32_t plane;
    SinkingFrame sinking;
    Cell cells[PixelCount];
} Canvas;
typedef struct {int x,y,number;} Harbour;
typedef struct {
    int x,y,labelX,labelY;
    int port; // 1-based game port, zero for a position at sea
} GlobeMarker;
enum { MaxVessels=128 };
typedef struct {
    int lon,lat,port,pen,route,direction;
} Vessel;
typedef struct {
    double x,y,heading;
    bool rescue;
    double raftX,raftY;
    int stern,bow,timerX,timerY;
    unsigned elapsed,limit;
} Manoeuvre;
typedef struct Scene {
    uint32_t company; // owner of the last company banner / captain's card
    Vessel vessels[MaxVessels];
    int vesselCount;
    Manoeuvre manoeuvre;
    Harbour harbours[32];
    int harbourCount;
    int signX,signY;
    bool signVisible;
    unsigned dockStart;
    uint16_t dockColors[11];
    int longitude,latitude;
    GlobeMarker globeMarker;
    int liftFloor,liftOpening;
    int rudder,throttle,speed;
    int radarDX,radarDY;
    Panel panels[MaxPanels];
    int panelCount;
    Canvas layers[10];
    Cell temp[PixelCount];
    Label labels[MaxLabels];
    int labelCount;
} Scene;
typedef enum { BrokerNone, BrokerFloors, BrokerOffers, BrokerHighTech } BrokerLayout;
BrokerLayout brokerLayout(Machine *m);
Canvas *canvas(Game *g,uint32_t bitmap);
void pictureLoaded(Game *g,uint32_t bm,int id);
void captureManoeuvre(Game *g);
void captureVessel(Game *g,int pen);
void captureGlobe(Game *g,uint32_t bm);
void captureGlobeMarker(Game *g,int x,int y,int labelX,int labelY,bool homePort);
void clearLayer(Game *g,uint32_t bm);
void classicLegends(Game *g,uint8_t *rgba);
void fillPanel(Game *g,uint32_t bm,int x,int y,int w,int h,int pen);
void eraseLabels(Game *g,uint32_t bm,int x,int y,int w,int h);
void copyLayer(Game *g,uint32_t source,int x,int y,uint32_t dest,int dx,int dy,int w,int h,int mode);
void trackLabel(Game *g,uint32_t bm,int x,int y,int width,int height,int color,const char *text);
