#pragma once
#import <Cocoa/Cocoa.h>
#import "scene.h"

NSArray<NSString *> *languageNames(void);
void selectLanguage(NSInteger index);
NSString *languageCode(void);
BOOL unicodeGame(void);
NSString *appText(NSString *key);
NSString *gameText(NSString *source);
void localizeClassic(Game *g,uint8_t *rgba);
