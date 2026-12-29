#import <Foundation/Foundation.h>
#import "scene.h"
@class AVAudioEngine;

@interface POCSoundtrack : NSObject
@property(nonatomic) float volume;
@property(nonatomic,getter=isPaused) BOOL paused;
- (instancetype)initWithResources:(NSURL *)directory engine:(AVAudioEngine *)engine;
- (void)advance:(Game *)game;
- (void)stop;
@end
