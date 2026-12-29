#import "Soundtrack.h"
#import <AVFoundation/AVFoundation.h>

typedef NS_ENUM(NSInteger, MusicScene) {
    BeforeMusic, MusicWorldMap, MusicPlanning, MusicHarbour, MusicLift
};

// Both renderers retain the source picture IDs. Use those instead of labels,
// palette values or the simulation's start/stop switch.
static MusicScene musicScene(Game *game,MusicScene previous){
    Machine *m=&game->cpu;
    Canvas *layer=canvas(game,L(SCREEN+0x244));
    if(!layer)return previous;
    const Cell *cells=layer->cells;
    if(cells[10*WIDTH+10].picture==1)return MusicWorldMap;
    if(previous==BeforeMusic)return previous;
    if(cells[50*WIDTH+50].picture==13)return MusicHarbour;
    int picture=cells[70*WIDTH+80].picture;
    if(picture==7||brokerLayout(m)==BrokerFloors)return MusicLift;
    // Office, accounts, dry dock, ship offers and passage planning.
    if(picture==6||picture==8||(picture>=26&&picture<=33)||
       picture==GlobePicture+1||cells[110*WIDTH+140].picture==36||
       cells[114*WIDTH+124].picture==2)return MusicPlanning;
    // The globe's fleet selector has no background picture of its own.
    uint32_t first=L(WINDOW+62);
    if(!picture&&first&&W(first+38)==1&&L(first)&&W(L(first)+38)==201)return MusicPlanning;
    // Advice and sales can open directly as text-only dialogs on a floor.
    if(previous==MusicLift&&first)return MusicPlanning;
    // Keep the current cue across text-only screens, dialogs and redraws.
    return previous;
}

// Stream both tracks through the same AVAudioEngine and output device as
// the game effects. Keep one playthrough queued beyond the current one.
@interface MusicLoop : NSObject
@property(nonatomic,readonly) AVAudioPlayerNode *player;
- (instancetype)initWithURL:(NSURL *)url engine:(AVAudioEngine *)engine;
- (void)mix:(float)gain;
- (void)stop;
@end

@implementation MusicLoop {
    AVAudioFile *file;
    BOOL queued;
}
- (instancetype)initWithURL:(NSURL *)url engine:(AVAudioEngine *)engine {
    if(!(self=[super init]))return nil;
    NSError *error=nil;
    if(![url checkResourceIsReachableAndReturnError:NULL])return nil;
    file=[[AVAudioFile alloc] initForReading:url error:&error];
    if(!file||file.length<=0){
        NSLog(@"Cannot read %@ – %@",url.lastPathComponent,error.localizedDescription);
        return nil;
    }
    _player=[AVAudioPlayerNode new];
    [engine attachNode:_player];
    [engine connect:_player to:engine.mainMixerNode format:file.processingFormat];
    _player.volume=0;
    return self;
}
- (void)enqueue {
    __weak MusicLoop *weakSelf=self;
    [_player scheduleSegment:file startingFrame:0 frameCount:(AVAudioFrameCount)file.length
                      atTime:nil completionCallbackType:AVAudioPlayerNodeCompletionDataRendered
           completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type){
        dispatch_async(dispatch_get_main_queue(),^{
            MusicLoop *loop=weakSelf;
            if(loop && loop->queued)[loop enqueue];
        });
    }];
}
- (void)mix:(float)gain {
    _player.volume=gain;
    if(gain<=0){
        if(_player.playing)[_player pause];
    }else if(!_player.playing && _player.engine.running){
        if(!queued){
            queued=YES;
            [self enqueue];
            [self enqueue];
        }
        [_player play];
    }
}
- (void)stop {
    queued=NO;
    [_player stop];
}
@end

@implementation POCSoundtrack {
    MusicScene scene;
    MusicLoop *routes,*horizons;
    int routesGain,horizonsGain;
}
- (instancetype)initWithResources:(NSURL *)directory engine:(AVAudioEngine *)engine {
    if(!(self=[super init]))return nil;
    NSURL *music=[directory URLByAppendingPathComponent:@"Music" isDirectory:YES];
    routes=[[MusicLoop alloc] initWithURL:[music URLByAppendingPathComponent:@"Global Routes.m4a"] engine:engine];
    horizons=[[MusicLoop alloc] initWithURL:[music URLByAppendingPathComponent:@"Global Horizons.m4a"] engine:engine];
    return self;
}
enum { FadeTicks=50 };
- (void)applyMix {
    float master=_paused?0:_volume/FadeTicks;
    // The supplied Routes master measures 3.2 LU louder than Horizons.
    [routes mix:master*routesGain*0.692f];
    [horizons mix:master*horizonsGain];
}
- (void)setVolume:(float)value {
    _volume=fminf(1,fmaxf(0,value));
    [self applyMix];
}
- (void)setPaused:(BOOL)value {
    _paused=value;
    [self applyMix];
}
- (void)advance:(Game *)game {
    if(_paused)return;
    MusicScene next=musicScene(game,scene);
    // Stop both cues on the first frame of the ride or floor selector,
    // even during a crossfade. Pausing the nodes retains their positions.
    if(next==MusicLift){
        if(scene!=MusicLift){
            scene=next;
            routesGain=horizonsGain=0;
            [self applyMix];
        }
        return;
    }
    // Start on the very first frame showing START. This is independent of
    // the simulation switch and of how far the simulation has advanced.
    if(scene==BeforeMusic && next==MusicWorldMap){
        scene=next;
        routesGain=FadeTicks;
        [self applyMix];
        return;
    }
    scene=next;
    int a=scene==MusicWorldMap?FadeTicks:0,b=scene==MusicPlanning?FadeTicks:0;
    if(routesGain==a && horizonsGain==b){
        if(_volume>0 && ((a && routes && !routes.player.playing)||
                         (b && horizons && !horizons.player.playing)))[self applyMix];
        return;
    }
    routesGain+=(a>routesGain)-(a<routesGain);
    horizonsGain+=(b>horizonsGain)-(b<horizonsGain);
    [self applyMix];
}
- (void)stop {
    [routes stop];
    [horizons stop];
    routesGain=horizonsGain=0;
    scene=BeforeMusic;
}
@end
