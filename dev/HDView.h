#import <Cocoa/Cocoa.h>
#import "scene.h"

enum { HDScale=12, HDWidth=WIDTH*HDScale, HDHeight=HEIGHT*HDScale };
NSCursor *hdAnchorCursor(void);
void hdMapControlPointer(Game *g,int *x,int *y);
@interface HDView : NSObject
@property(nonatomic,readonly) NSUInteger revision;
@property(nonatomic,readonly) const uint32_t *pixels;
- (instancetype)initWithResources:(const char *)resource german:(BOOL)german;
- (void)draw:(Game *)game classic:(const uint8_t *)rgba;
@end
