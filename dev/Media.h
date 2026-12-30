#pragma once
#import <Foundation/Foundation.h>

static NSURL *POCMediaRoot(void){
    NSProcessInfo *info=NSProcessInfo.processInfo;
    NSString *base=[NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"Ports of Call"];
    if([info.arguments containsObject:@"--smoke"] && [info.environment[@"POC_TEST_ROOT"] length])
        base=info.environment[@"POC_TEST_ROOT"];
    return [NSURL fileURLWithPath:[base stringByAppendingPathComponent:@"Work"] isDirectory:YES];
}

#ifdef POC_MEDIA_INSTALLER
#import <CommonCrypto/CommonDigest.h>
static NSString *mediaHash(NSURL *url){
    NSData *data=[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:NULL];
    if(!data||data.length>120*1024*1024)return nil;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    NSMutableString *s=[NSMutableString string];
    for(unsigned i=0;i<sizeof hash;i++)[s appendFormat:@"%02x",hash[i]];
    return s;
}
static BOOL mediaComplete(NSURL *root,NSArray<NSString*> *manifest){
    if(manifest.count<4)return NO;
    for(NSUInteger i=2;i<manifest.count;i++)@autoreleasepool{
        NSString *row=manifest[i];
        if(!row.length)continue;
        if(row.length<68)return NO;
        NSRange space=[row rangeOfString:@" " options:0 range:NSMakeRange(65,row.length-65)];
        if(space.location==NSNotFound)return NO;
        NSURL *url=[root URLByAppendingPathComponent:[row substringFromIndex:space.location+1]];
        if(![[row substringToIndex:64] isEqualToString:mediaHash(url)])return NO;
    }
    return YES;
}
static void installMedia(void (^finished)(NSString *)){
    NSURL *root=POCMediaRoot(),*parent=root.URLByDeletingLastPathComponent;
    NSFileManager *fm=NSFileManager.defaultManager;
    NSString *txt=[NSString stringWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"media" withExtension:@"txt"] encoding:NSUTF8StringEncoding error:NULL];
    NSArray<NSString*> *lines=[txt componentsSeparatedByString:@"\n"];
    if(lines.count<4){finished(@"media.txt");return;}
    NSError *err=nil;
    if(![fm createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:&err]){finished(err.localizedDescription);return;}
    if(mediaComplete(root,lines)){finished(nil);return;}
    NSURL *url=[NSURL URLWithString:lines[0]];
    if([NSProcessInfo.processInfo.arguments containsObject:@"--smoke"]){
        NSString *path=NSProcessInfo.processInfo.environment[@"POC_TEST_MEDIA"];
        if(path.length)url=[NSURL fileURLWithPath:path];
    }
    void (^unpack)(NSURL *,NSURLResponse *,NSError *)=^(NSURL *file,NSURLResponse *response,NSError *error){
        if(!file||error){finished(error.localizedDescription?:@"work.zip");return;}
        if(![mediaHash(file) isEqualToString:lines[1]]){finished(@"work.zip · SHA-256");return;}
        NSURL *tmp=[parent URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        NSError *failure=nil;
        NSTask *task=[NSTask new];
        task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/ditto"];
        task.arguments=@[@"-x",@"-k",file.path,tmp.path];
        BOOL ok=[task launchAndReturnError:&failure];
        if(ok){[task waitUntilExit];ok=!task.terminationStatus&&mediaComplete(tmp,lines);}
        if(ok){
            if([fm fileExistsAtPath:root.path])
                ok=[fm replaceItemAtURL:root withItemAtURL:tmp backupItemName:nil options:0 resultingItemURL:NULL error:&failure];
            else ok=[fm moveItemAtURL:tmp toURL:root error:&failure];
        }
        if(!ok)[fm removeItemAtURL:tmp error:NULL];
        finished(ok?nil:(failure.localizedDescription?:@"work.zip"));
    };
    if(url.isFileURL)unpack(url,nil,nil);
    else [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:unpack] resume];
}
#endif