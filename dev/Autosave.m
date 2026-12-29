#import "Autosave.h"
#include <errno.h>
#include <sys/xattr.h>
#include <unistd.h>

// Keep only a complete, loadable TRP between ticks. Never send Save commands to
// the active window: they can prompt, change the filename or delete a manual save.
NSData *POCCheckpoint(Game *g) {
    Machine *m=&g->cpu;
    if(!g->menu || !(g->menuEnabled & (1u<<3)) || g->requestPending ||
       g->ended || m->fault[0] || L(A4-0x77c4))return nil;

    // Same fields, order and big-endian bytes as the 1.1 writer at $15df2.
    enum { OwnerSize=0x45e, ShipSize=0x78, FirstOwner=A4+0x31d8 };
    unsigned owners=B(A4+0x31d7);
    if(!owners || owners>4)return nil;
    NSMutableData *data=[NSMutableData dataWithCapacity:71+owners*OwnerSize];
    [data appendBytes:str(0x15fce) length:32];
    uint8_t prefix[]={0x1a,B(A4+0x31d6)};
    [data appendBytes:prefix length:sizeof(prefix)];
    [data appendBytes:str(A4+0x31d2) length:4];
    [data appendBytes:str(A4+0x31d7) length:1];

    int32_t remaining=(int32_t)L(A4+0x31ce);
    if(remaining>0){
        remaining-=(int32_t)(g->now/1000-L(A4-0x77bc));
        if(remaining<0)remaining=300; // Original grace period
    }
    uint32_t seconds=CFSwapInt32HostToBig((uint32_t)remaining);
    [data appendBytes:&seconds length:4];
    [data appendBytes:str(A4+0x4354) length:4];
    [data appendBytes:str(A4+0x4350) length:4];
    [data appendBytes:str(A4-0x3904) length:12];

    unsigned ships=0;
    for(unsigned i=0;i<owners;i++){
        uint32_t owner=FirstOwner+i*OwnerSize;
        [data appendBytes:str(owner) length:OwnerSize];
        for(uint32_t ship=L(owner+0x52);ship;ship=L(ship)){
            // Reject incomplete lists or cycles instead of replacing a good save.
            if(ship<0x100000 || ship>0xc00000-ShipSize || ++ships>1024)return nil;
            [data appendBytes:str(ship) length:ShipSize];
        }
    }
    [data appendBytes:str(0x15fee) length:8];
    return data;
}

static const char marker[]="com.luigi.amiga.portsofcall.autosave";
static BOOL automaticFile(const char *path) {
    char value;
    return getxattr(path,marker,&value,1,0,XATTR_NOFOLLOW)==1 && value=='1';
}

BOOL POCLoadedAutosave(Game *g) {
    Machine *m=&g->cpu;
    const char *path=str(A4+0x46d6);
    if(strncasecmp(path,"games/",6) || strchr(path+6,'/'))return NO;
    char file[PATH_MAX];
    int length=snprintf(file,sizeof file,"%s/%s",g->save,path+6);
    return length>0 && length<PATH_MAX && automaticFile(file);
}

BOOL POCWriteAutosave(NSData *checkpoint, NSString *folder, NSError **error) {
    if(!checkpoint)return YES;
    NSString *temp=[folder stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if(![checkpoint writeToFile:temp options:NSDataWritingWithoutOverwriting error:error])return NO;

    // Publish the full file in a single rename. A same-named manual save must
    // survive, even when it predates the first run with autosaving enabled.
    const char *source=temp.fileSystemRepresentation;
    int failure=0;
    if(setxattr(source,marker,"1",1,0,0)<0)failure=errno;
    for(unsigned slot=1;!failure;slot++){
        NSString *name=slot==1 ? @"Autosave.trp" : [NSString stringWithFormat:@"Autosave-%u.trp",slot];
        NSString *target=[folder stringByAppendingPathComponent:name];
        const char *dest=target.fileSystemRepresentation;
        BOOL replace=automaticFile(dest);
        if(renamex_np(source,dest,replace?0:RENAME_EXCL)==0)return YES;
        if(errno!=EEXIST || replace)failure=errno;
    }
    unlink(source);
    if(error)*error=[NSError errorWithDomain:NSPOSIXErrorDomain code:failure userInfo:nil];
    return NO;
}
