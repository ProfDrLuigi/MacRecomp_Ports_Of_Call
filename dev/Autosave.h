#import <Foundation/Foundation.h>
#import "os.h"

// Return nil whenever the original game has disabled saving.
NSData *POCCheckpoint(Game *game);
BOOL POCLoadedAutosave(Game *game);
BOOL POCWriteAutosave(NSData *checkpoint, NSString *folder, NSError **error);
