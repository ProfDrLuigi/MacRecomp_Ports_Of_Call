#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#define RAM_SIZE 0x1000000u
typedef struct {
    uint8_t *ram;
    uint32_t r[16],pc,sr,beam;
    bool n,z,v,c,x;
    char fault[256];
} Machine;
void step(Machine *m);
uint32_t pixel(Machine *m,uint32_t bitmap,int x,int y);
void put_pixel(Machine *m,uint32_t bitmap,int x,int y,uint32_t value,uint32_t mask);
void bitmap_blit(Machine *m,uint32_t source,int sx,int sy,uint32_t target,int dx,int dy,int width,int height,uint32_t minterm,uint32_t mask);
void render(Machine *m,uint32_t bitmap,const uint16_t *palette,uint8_t *rgba,int width,int height);
