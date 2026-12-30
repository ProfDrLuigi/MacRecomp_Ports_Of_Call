#import "HDView.h"
#import "Localization.h"
#include <assert.h>
#import <ImageIO/ImageIO.h>
#import <CoreText/CoreText.h>

typedef struct {
    uint32_t *data;
    int width,height;
} Artwork;

static uint32_t rgba(int r,int g,int b){
    return 0xff000000u|(b<<16)|(g<<8)|r;
}
static uint32_t color(unsigned rgb){
    return rgba((rgb>>16)&255,(rgb>>8)&255,rgb&255);
}
static uint32_t shade(uint32_t c,int n){
    int r=(c&255)+n,g=(c>>8&255)+n,b=(c>>16&255)+n;
    return rgba(MAX(0,MIN(255,r)),MAX(0,MIN(255,g)),MAX(0,MIN(255,b)));
}
static void fill(CGContextRef ctx,unsigned rgb){
    CGContextSetRGBFillColor(ctx,(rgb>>16)/255.,(rgb>>8&255)/255.,(rgb&255)/255.,1);
}
static void stroke(CGContextRef ctx,unsigned rgb,float width){
    CGContextSetLineWidth(ctx,width);
    CGContextSetRGBStrokeColor(ctx,(rgb>>16)/255.,(rgb>>8&255)/255.,(rgb&255)/255.,1);
}
// The Classic pointer has two curved flukes and an eye at the heel.
// Keep it as a vector cursor so Retina and standard displays use the
// same tip and AppKit can move it independently of the game clock.
NSCursor *hdAnchorCursor(void){
    static NSCursor *cursor;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSImage *image=[NSImage imageWithSize:NSMakeSize(32,32) flipped:YES drawingHandler:^BOOL(NSRect dst){
            (void)dst;
            CGContextRef c=NSGraphicsContext.currentContext.CGContext;
            CGContextSetLineJoin(c,kCGLineJoinRound);
            CGContextSetLineCap(c,kCGLineCapRound);
            CGMutablePathRef arrow=CGPathCreateMutable();
            CGPathMoveToPoint(arrow,NULL,3,3);
            CGPathAddCurveToPoint(arrow,NULL,12,2,18,3,23,9);
            CGPathAddQuadCurveToPoint(arrow,NULL,16,6.6,9,7);
            CGPathAddLineToPoint(arrow,NULL,20,18);
            CGPathAddLineToPoint(arrow,NULL,18,20);
            CGPathAddLineToPoint(arrow,NULL,7,9);
            CGPathAddQuadCurveToPoint(arrow,NULL,6.6,16,9,23);
            CGPathAddCurveToPoint(arrow,NULL,3,18,2,12,3,3);
            CGPathCloseSubpath(arrow);
            CGPathAddEllipseInRect(arrow,NULL,CGRectMake(18,18,9,9));
            for(int i=0;i<3;i++){
                CGContextSaveGState(c);
                if(!i)CGContextTranslateCTM(c,1.4,2.4);
                unsigned ink=i==0?0xff8100:i==1?0xffffff:0x070b0e;
                stroke(c,ink,i==0?3.5:i==1?3.2:0.6);
                fill(c,ink);CGContextAddPath(c,arrow);CGContextDrawPath(c,kCGPathFillStroke);
                CGContextRestoreGState(c);
            }
            CGPathRelease(arrow);
            fill(c,0xffffff);CGContextFillEllipseInRect(c,CGRectMake(20.3,20.3,4.4,4.4));
            return YES;
        }];
        cursor=[[NSCursor alloc] initWithImage:image hotSpot:NSMakePoint(1.5,1.5)];
    });
    return cursor;
}

static void rounded(CGContextRef ctx,CGRect box,float radius,unsigned face,unsigned edge){
    CGPathRef path=CGPathCreateWithRoundedRect(box,radius,radius,NULL);
    CGContextAddPath(ctx,path);
    fill(ctx,face);
    stroke(ctx,edge,0.42);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    CGPathRelease(path);
}
static void enamel(CGContextRef ctx,CGRect box,float radius,unsigned top,unsigned bottom){
    CGFloat colors[]={
        (top>>16)/255.,(top>>8&255)/255.,(top&255)/255.,1,
        (bottom>>16)/255.,(bottom>>8&255)/255.,(bottom&255)/255.,1
    };
    CGGradientRef gradient=CGGradientCreateWithColorComponents(CGBitmapContextGetColorSpace(ctx),colors,NULL,2);
    CGContextSaveGState(ctx);
    CGPathRef path=CGPathCreateWithRoundedRect(box,radius,radius,NULL);
    CGContextAddPath(ctx,path);CGContextClip(ctx);
    CGContextDrawLinearGradient(ctx,gradient,box.origin,CGPointMake(box.origin.x,CGRectGetMaxY(box)),0);
    CGPathRelease(path);
    CGContextRestoreGState(ctx);
    CGGradientRelease(gradient);
}

// Core Graphics shadows on the bitmap are in device pixels, with y up.
static void castShadow(CGContextRef ctx,CGFloat x,CGFloat y,CGFloat blur,CGFloat alpha){
    CGColorRef shade=CGColorCreateGenericRGB(0.01,0.02,0.03,alpha);
    CGContextSetShadowWithColor(ctx,CGSizeMake(x*HDScale,-y*HDScale),blur*HDScale,shade);
    CGColorRelease(shade);
}

static void lineSegment(CGContextRef ctx,CGFloat x,CGFloat y,CGFloat u,CGFloat v){
    CGContextMoveToPoint(ctx,x,y);
    CGContextAddLineToPoint(ctx,u,v);
    CGContextStrokePath(ctx);
}

// Multi-stop reflection across brushed metal and glass.
static void sheen(CGContextRef ctx,CGRect box,BOOL horizontal,const unsigned *stops,int count){
    CGFloat colors[32];
    assert(count>1&&count<=8);
    for(int i=0;i<count;i++){
        unsigned rgb=stops[i];
        colors[4*i]=(rgb>>16)/255.;
        colors[4*i+1]=(rgb>>8&255)/255.;
        colors[4*i+2]=(rgb&255)/255.;
        colors[4*i+3]=1;
    }
    CGGradientRef gradient=CGGradientCreateWithColorComponents(CGBitmapContextGetColorSpace(ctx),colors,NULL,count);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,box);
    CGPoint end=horizontal?CGPointMake(CGRectGetMaxX(box),box.origin.y):CGPointMake(box.origin.x,CGRectGetMaxY(box));
    CGContextDrawLinearGradient(ctx,gradient,box.origin,end,0);
    CGContextRestoreGState(ctx);
    CGGradientRelease(gradient);
}

static void bolt(CGContextRef ctx,CGFloat x,CGFloat y,CGFloat r){
    CGRect box=CGRectMake(x-r,y-r,2*r,2*r);
    fill(ctx,0x231a15);CGContextFillEllipseInRect(ctx,CGRectOffset(CGRectInset(box,-0.16,-0.16),0.18,0.29));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx,box);CGContextClip(ctx);
    sheen(ctx,box,NO,(unsigned[]){0xffedb5,0xd4a465,0x6a4621,0x452a15},4);
    stroke(ctx,0x483122,0.27*r);
    lineSegment(ctx,x-r*0.58,y-r*0.36,x+r*0.58,y+r*0.36);
    CGContextRestoreGState(ctx);
}

static void raisedPlate(CGContextRef ctx,CGRect box,CGFloat radius,unsigned top,unsigned bottom){
    CGContextSaveGState(ctx);
    castShadow(ctx,1.6,2.1,2.3,0.58);
    rounded(ctx,box,radius,0x080f16,0x060d12);
    CGContextRestoreGState(ctx);
    enamel(ctx,CGRectInset(box,0.34,0.34),radius,0xffe6a8,0x68411e);
    rounded(ctx,CGRectInset(box,1.05,1.05),radius-0.65,0x262525,0x6b502d);
    enamel(ctx,CGRectInset(box,1.4,1.4),radius-0.85,top,bottom);
}

static void statusHeader(CGContextRef ctx,CGRect box,int pen){
    // Use the current Amiga palette for the company/captain banner.
    int r=((pen>>8)&15)*17,g=((pen>>4)&15)*17,b=(pen&15)*17;
    unsigned top=(MIN(255,(int)(r*0.9)+22)<<16)|(MIN(255,(int)(g*0.9)+22)<<8)|MIN(255,(int)(b*0.9)+22);
    unsigned bottom=((r*9/16)<<16)|((g*9/16)<<8)|(b*9/16);
    enamel(ctx,box,0,top,bottom);
    fill(ctx,0xf5c681);CGContextFillRect(ctx,CGRectMake(0,CGRectGetMaxY(box)-0.45,WIDTH,0.45));
}

static void panelFrame(CGContextRef ctx,CGRect box,BOOL alert){
    CGFloat radius=MIN(5.5,box.size.height*0.15);
    CGContextSaveGState(ctx);
    castShadow(ctx,1.3,1.7,2.1,0.50);
    rounded(ctx,box,radius,0x07121d,0x050c13);
    CGContextRestoreGState(ctx);
    rounded(ctx,CGRectInset(box,0.6,0.6),radius,0xb47d3e,0xffdb94);
    CGRect inner=CGRectInset(box,1.35,1.35);
    rounded(ctx,inner,radius-0.8,0x10273b,0x42280f);
    enamel(ctx,CGRectInset(inner,0.25,0.25),radius-0.9,alert?0x52242a:0x193b51,alert?0x241823:0x091c2c);
    stroke(ctx,0xf6d498,0.24);
    CGContextMoveToPoint(ctx,CGRectGetMinX(box)+radius,CGRectGetMinY(box)+0.7);
    CGContextAddLineToPoint(ctx,CGRectGetMaxX(box)-radius,CGRectGetMinY(box)+0.7);
    CGContextStrokePath(ctx);
    if(box.size.height>=36&&box.size.width>=78){
        for(int i=0;i<4;i++){
            CGFloat x=(i&1)?CGRectGetMaxX(box)-3.5:box.origin.x+3.5;
            CGFloat y=(i&2)?CGRectGetMaxY(box)-3.5:box.origin.y+3.5;
            fill(ctx,0xf5c773);
            CGContextFillEllipseInRect(ctx,CGRectMake(x-0.8,y-0.8,1.6,1.6));
            stroke(ctx,0x5d371b,0.28);
            CGContextMoveToPoint(ctx,x-0.45,y-0.35);
            CGContextAddLineToPoint(ctx,x+0.45,y+0.35);
            CGContextStrokePath(ctx);
        }
    }
}

static void button(CGContextRef ctx,CGRect rect,unsigned face,unsigned border){
    if(rect.size.width<2||rect.size.height<2)return;
    float r=MIN(2.5,rect.size.height*0.24);
    rounded(ctx,CGRectInset(rect,0.22,0.22),r,0x030b12,0x05101b);
    CGRect inner=CGRectInset(rect,0.65,0.65);
    rounded(ctx,inner,r,face,border);
    unsigned brighter=face==0x164264?0x305f7e:face==0x183eaf?0x456bdd:face;
    unsigned darker=face==0x164264?0x0d293e:face==0x9d3027?0x671f1d:face==0x20435b?0x0e2436:face==0x183eaf?0x0d1b75:face;
    enamel(ctx,CGRectInset(inner,0.28,0.28),r-0.25,brighter,darker);
    stroke(ctx,0xf3d394,0.22);
    CGContextMoveToPoint(ctx,CGRectGetMinX(inner)+r,CGRectGetMinY(inner)+0.4);
    CGContextAddLineToPoint(ctx,CGRectGetMaxX(inner)-r,CGRectGetMinY(inner)+0.4);
    CGContextStrokePath(ctx);
}
static void lever(CGContextRef ctx,CGRect track,float y){
    rounded(ctx,track,1.3,0x04101c,0x9b713b);
    float mid=CGRectGetMidX(track);
    enamel(ctx,CGRectMake(mid-0.8,track.origin.y+1,1.6,track.size.height-2),0.7,0x7d99a2,0xd4e7e4);
    stroke(ctx,0xf4ca81,0.42);
    for(int i=0;i<=20;i++){
        float tick=track.origin.y+2+(track.size.height-4)*i/20;
        float len=i%5?2.7:5;
        CGContextMoveToPoint(ctx,track.origin.x-1,tick);
        CGContextAddLineToPoint(ctx,track.origin.x-1-len,tick);
        CGContextMoveToPoint(ctx,CGRectGetMaxX(track)+1,tick);
        CGContextAddLineToPoint(ctx,CGRectGetMaxX(track)+1+len,tick);
    }
    CGContextStrokePath(ctx);
    button(ctx,CGRectMake(track.origin.x-1,y-2.6,track.size.width+2,5.2),0xb78337,0xffdf96);
    fill(ctx,0xffe6a3);
    CGContextFillRect(ctx,CGRectMake(track.origin.x+1,y-0.32,track.size.width-2,0.64));
}
// Keep both faces private to the HD renderer. Opening the files directly
// also avoids picking up a different Noto Sans installed by the player.
static NSFont *notoFaces[2];
static void loadHDFonts(NSString *folder){
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSArray<NSString *> *names=@[@"NotoSans-Regular",@"NotoSans-SemiBold"];
        for(int i=0;i<2;i++){
            NSString *file=[NSString stringWithFormat:@"Fonts/%@.ttf",names[i]];
            NSURL *url=[NSURL fileURLWithPath:[folder stringByAppendingPathComponent:file]];
            CGDataProviderRef data=CGDataProviderCreateWithURL((__bridge CFURLRef)url);
            CGFontRef face=data?CGFontCreateWithDataProvider(data):NULL;
            if(data)CGDataProviderRelease(data);
            if(face){
                notoFaces[i]=CFBridgingRelease(CTFontCreateWithGraphicsFont(face,12,NULL,NULL));
                CGFontRelease(face);
            }
            if(!notoFaces[i])NSLog(@"Missing HD font %@",file);
        }
    });
}

static NSFont *hdFont(CGFloat size,BOOL emphasis){
    NSFont *face=notoFaces[emphasis?1:0]?:notoFaces[emphasis?0:1];
    if(!face)return [NSFont systemFontOfSize:size weight:emphasis?NSFontWeightSemibold:NSFontWeightRegular];
    return CFBridgingRelease(CTFontCreateCopyWithAttributes((__bridge CTFontRef)face,size,NULL,NULL));
}

// One shaped line determines the fit, baseline and insertion point. In
// particular, the Amiga glyph advances do not match the HD font.
static void typeset(CGContextRef ctx,NSString *string,CGRect rect,CGFloat size,unsigned rgb,
                    NSTextAlignment alignment,BOOL bold,CFIndex caret,BOOL sharedRow){
    if(rect.size.width<=0||rect.size.height<=0)return;
    if(caret==kCFNotFound)string=gameText(string);
    if(!string.length)return;
    NSFont *font=hdFont(size,bold);
    if(unicodeGame()){
        NSString *code=languageCode();
        if([code isEqualToString:@"ja"]||[code isEqualToString:@"zh-Hans"]){
            BOOL ja=[code isEqualToString:@"ja"];
            NSString *face=ja?(bold?@"HiraginoSans-W6":@"HiraginoSans-W3"):(bold?@"PingFangSC-Semibold":@"PingFangSC-Regular");
            font=[NSFont fontWithName:face size:size]?:font;
        }
    }
    NSDictionary *attrs=@{NSFontAttributeName:font,(__bridge NSString *)kCTForegroundColorFromContextAttributeName:@YES};
    NSAttributedString *text=[[NSAttributedString alloc] initWithString:string attributes:attrs];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    CGFloat width=CTLineGetTypographicBounds(line,NULL,NULL,NULL);
    CGFloat scale=width>rect.size.width?rect.size.width/width:1;
    CGFloat margin=rect.size.width-width*scale;
    CGFloat x=rect.origin.x+(alignment==NSTextAlignmentCenter?margin*0.5:alignment==NSTextAlignmentRight?margin:0);
    CGFloat baseline=CGRectGetMidY(rect)+size*0.32;
    if(!sharedRow&&caret<0){
        CGRect bounds=CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds);
        if(!CGRectIsEmpty(bounds))baseline=CGRectGetMidY(rect)+CGRectGetMidY(bounds);
    }
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,x,baseline);
    CGContextScaleCTM(ctx,scale,-1);
    CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
    CGContextSetTextPosition(ctx,0,0);
    fill(ctx,rgb);
    CTLineDraw(line,ctx);
    CGContextRestoreGState(ctx);
    if(caret>=0){
        CGFloat pos=x+scale*CTLineGetOffsetForStringIndex(line,MIN(caret,(CFIndex)string.length),NULL);
        fill(ctx,0xaffffe);
        CGContextFillRect(ctx,CGRectMake(pos,rect.origin.y+2,0.5,rect.size.height-4));
    }
    CFRelease(line);
}

static void drawTextLine(CGContextRef ctx,NSString *string,CGRect rect,CGFloat size,unsigned rgb,BOOL center,CFIndex caret,BOOL sharedRow){
    typeset(ctx,string,rect,size,rgb,center?NSTextAlignmentCenter:NSTextAlignmentLeft,center,caret,sharedRow);
}

static void rowText(CGContextRef ctx,NSString *value,CGRect rect,CGFloat size,unsigned ink,BOOL bold,BOOL right){
    typeset(ctx,value,rect,size,ink,right?NSTextAlignmentRight:NSTextAlignmentLeft,bold,kCFNotFound,YES);
}

static void words(CGContextRef ctx,NSString *string,CGRect rect,float size,unsigned rgb,BOOL center){
    if(string.length)drawTextLine(ctx,string,rect,size,rgb,center,kCFNotFound,NO);
}
static CGImageRef imageFile(NSString *folder,NSString *name){
    NSURL *url=[NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
    CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);
    if(!src)return NULL;
    CGImageRef img=CGImageSourceCreateImageAtIndex(src,0,NULL);
    CFRelease(src);
    return img;
}
static void dialText(CGContextRef ctx,NSString *string,float x,float y,float width,float height){
    words(ctx,string,CGRectMake(x,y,width,height),height*0.68,0xffe6b5,YES);
}
static CGRect fuelReadout(int row){
    static const int y[]={57,72,100};
    return CGRectMake(171,y[row],67,14);
}

static void fuelPanel(CGContextRef ctx,BOOL german){
    raisedPlate(ctx,CGRectMake(14,26,163,19),2.2,0x405e70,0x1d3447);
    bolt(ctx,18,35.5,1.05);bolt(ctx,173,35.5,1.05);
    words(ctx,german?@"Bitte tanken":@"Please refuel",CGRectMake(21,26,149,19),10.5,0xfff1d7,YES);
    raisedPlate(ctx,CGRectMake(0.65,48.3,318.7,130.3),2.4,0x476171,0x20394b);
    // Quarter marks coincide with the centres of the live buttons.
    for(int i=0;i<9;i++){
        CGFloat y=58.5+i*14;
        CGContextSaveGState(ctx);
        castShadow(ctx,1.05,1.25,0.65,0.87);
        stroke(ctx,0xffe6ac,i%2?0.65:0.95);
        lineSegment(ctx,i%2?43:39,y,45.8,y);
        if(i%2==0){
            NSString *text=[NSString stringWithFormat:@"%d%%",100-i/2*25];
            words(ctx,text,CGRectMake(5,y-6.5,31,13),10.2,0xfff7e8,YES);
        }
        CGContextRestoreGState(ctx);
    }
    CGRect frame=CGRectMake(83,51,81,125);
    raisedPlate(ctx,frame,2.1,0x967447,0x463721);
    enamel(ctx,CGRectInset(frame,1.45,1.45),0.85,0xb99864,0x634628);
    rounded(ctx,CGRectMake(86.7,55.25,73.6,118),0.8,0x100f10,0xe0bd82);
    for(int i=0;i<8;i++){
        bolt(ctx,85.2,53.35+17.15*i,0.93);
        bolt(ctx,161.8,53.35+17.15*i,0.93);
    }
    for(int i=0;i<3;i++){
        bolt(ctx,103.5+20*i,53.35,0.93);
        bolt(ctx,103.5+20*i,174,0.93);
    }
    raisedPlate(ctx,CGRectMake(167,53,75,65),1.85,0x686459,0x353639);
    for(int i=0;i<3;i++){
        CGRect box=fuelReadout(i);
        CGContextSaveGState(ctx);
        castShadow(ctx,0.65,0.85,0.45,0.68);
        rounded(ctx,box,0.8,0x755028,0x2d2119);
        CGContextRestoreGState(ctx);
        enamel(ctx,box,0.8,0xffe7a3,0xba8243);
        enamel(ctx,CGRectInset(box,0.76,0.76),0.36,0x010407,0x09131a);
    }
    for(int i=0;i<3;i++){
        NSString *text=i==0?(german?@"Bunker-C-Öl":@"Bunker C oil"):
                       i==1?(german?@"0,9 bis 1,08 g/cm³":@"0.9 to 1.08 g/cm³"):
                            (german?@"bei 15 °C":@"at 15 °C");
        words(ctx,text,CGRectMake(165,126+16*i,150,12),i==0?8.6:7.6,0xfff3d9,YES);
    }
}

// Read the contiguous oil column from the game. Individual pixels of
// the empty metal backing use the oil colour too (Classic dithering).
static void fuelGlass(CGContextRef ctx,const uint8_t *indices){
    int top=169;
    while(top>56){
        int n=0;
        for(int x=88;x<158;x++)n+=indices[(top-1)*WIDTH+x]==15;
        if(n<68)break;
        top--;
    }
    CGRect tank=CGRectMake(88,56.5,71,115.5);
    CGFloat surface=58.5+112.0*(top-56)/113.0;
    if(top==56)surface=CGRectGetMinY(tank);
    if(top==169)surface=CGRectGetMaxY(tank);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,tank);
    sheen(ctx,tank,YES,(unsigned[]){0x302a27,0x6a5848,0xa48c70,0xd3c0a3,0x95816d,0x433832},6);
    if(surface<CGRectGetMaxY(tank)){
        CGRect oil=CGRectMake(tank.origin.x,surface,tank.size.width,CGRectGetMaxY(tank)-surface);
        sheen(ctx,oil,YES,(unsigned[]){0x1b130f,0x39251a,0x503320,0x543622,0x432919,0x221610},6);
        if(top!=56){
            stroke(ctx,0x211409,0.8);
            lineSegment(ctx,88,surface,159,surface);
            stroke(ctx,0xe4ac55,0.4);
            lineSegment(ctx,88,surface+0.5,159,surface+0.5);
        }
    }
    CGContextSetRGBFillColor(ctx,0,0,0,0.24);
    CGContextFillRect(ctx,CGRectMake(88,56.5,71,1.25));
    CGContextFillRect(ctx,CGRectMake(88,56.5,1.1,115.5));
    CGContextSetRGBFillColor(ctx,1,0.94,0.75,0.09);
    CGContextFillRect(ctx,CGRectMake(91,56.5,1.4,115.5));
    CGContextFillRect(ctx,CGRectMake(93.7,56.5,0.48,115.5));
    CGContextFillRect(ctx,CGRectMake(156.4,56.5,0.65,115.5));
    CGContextRestoreGState(ctx);
}

// The case is static. The moving marks use the same coordinates as the
// game's hit areas. The actual sweep is circular, even on the wider CRT art.
static const CGRect radarScope = {{25.5,50.5},{124,124}};
static const CGRect radarPower = {{203,59},{20,60}};
static const CGRect radarSpeed = {{242,59},{13,60}};
static const CGRect radarCourse = {{185,130},{80,12}};
static const CGRect radarHelm = {{185,155},{80,10}};

static void radarScrew(CGContextRef ctx,CGFloat x,CGFloat y,CGFloat angle){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,x,y);
    fill(ctx,0x151719);CGContextFillEllipseInRect(ctx,CGRectMake(-2.28,-2.1,4.7,4.7));
    CGContextAddEllipseInRect(ctx,CGRectMake(-2.05,-2.05,4.1,4.1));CGContextClip(ctx);
    sheen(ctx,CGRectMake(-2.1,-2.1,4.2,4.2),NO,(unsigned[]){0x989992,0xffffff,0x898d8b,0x454947,0xbfc4c1},5);
    CGContextRotateCTM(ctx,angle);
    stroke(ctx,0xe8e8dc,0.68);lineSegment(ctx,-1.85,0.22,1.85,0.22);
    stroke(ctx,0x272925,0.63);lineSegment(ctx,-1.85,-0.05,1.85,-0.05);
    CGContextRestoreGState(ctx);
}

static void radarPlate(CGContextRef ctx,CGRect box){
    CGContextSaveGState(ctx);
    castShadow(ctx,1.6,2.1,1.6,0.78);
    rounded(ctx,box,1.85,0x272928,0x383937);
    CGContextRestoreGState(ctx);
    enamel(ctx,box,1.8,0xebebe6,0x282a2c);
    enamel(ctx,CGRectInset(box,0.95,1.05),1.2,0x818280,0x626461);
    for(int i=0;i<4;i++){
        radarScrew(ctx,(i&1)?CGRectGetMaxX(box)-5:box.origin.x+5,
                       (i&2)?CGRectGetMaxY(box)-5:box.origin.y+5,(i&1)?-0.8:0.97);
    }
}

static void radarWindow(CGContextRef ctx,CGRect slot,unsigned top,unsigned bottom){
    enamel(ctx,CGRectInset(slot,-1.5,-1.5),0.9,0x141616,0xd7d8d1);
    rounded(ctx,CGRectInset(slot,-0.48,-0.48),0.48,0x141617,0x353639);
    enamel(ctx,slot,0.25,top,bottom);
    CGContextSetRGBFillColor(ctx,0,0,0,0.13);
    CGContextFillRect(ctx,CGRectMake(slot.origin.x,slot.origin.y,slot.size.width,0.65));
}

static void radarLamp(CGContextRef ctx,CGRect box,BOOL green,BOOL lit){
    CGContextSaveGState(ctx);
    castShadow(ctx,0.95,1.15,0.85,0.85);
    rounded(ctx,box,0.94,0x252928,0x3e4140);
    CGContextRestoreGState(ctx);
    enamel(ctx,box,0.88,0xffffff,0x414442);
    CGRect lens=CGRectInset(box,1.32,1.32);
    rounded(ctx,CGRectInset(lens,-0.55,-0.55),0.68,0x171b18,0x1d201d);
    CGContextSaveGState(ctx);
    if(lit){
        CGColorRef glow=CGColorCreateGenericRGB(green?0.1:1,green?1:0.16,0,0.78);
        CGContextSetShadowWithColor(ctx,CGSizeZero,1.5*HDScale,glow);
        CGColorRelease(glow);
        fill(ctx,green?0x00fa12:0xff3211);CGContextFillRect(ctx,lens);
    }
    CGContextRestoreGState(ctx);
    unsigned hi=green?(lit?0x62ff46:0x147023):(lit?0xff6844:0x993013);
    unsigned lo=green?(lit?0x00d60a:0x00360c):(lit?0xe71904:0x521408);
    enamel(ctx,lens,0.47,hi,lo);
    CGContextSetRGBFillColor(ctx,1,1,1,lit?0.48:0.18);
    CGContextFillRect(ctx,CGRectMake(lens.origin.x+0.34,lens.origin.y+0.34,lens.size.width-0.68,0.38));
}

static void radarKnob(CGContextRef ctx,CGFloat x,CGFloat y){
    for(int i=-3;i<=3;i++){
        CGFloat a=i*M_PI/6,s=sin(a),c=cos(a),len=i==0?10.3:9.55;
        stroke(ctx,0x252625,i==0?0.86:0.61);
        lineSegment(ctx,x+8.1*s,y-8.1*c,x+len*s,y-len*c);
    }
    CGRect edge=CGRectMake(x-7,y-7,14,14);
    CGContextSaveGState(ctx);
    castShadow(ctx,1.02,1.36,1.12,0.8);
    fill(ctx,0x2f3030);CGContextFillEllipseInRect(ctx,edge);
    CGContextRestoreGState(ctx);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx,edge);CGContextClip(ctx);
    sheen(ctx,edge,YES,(unsigned[]){0x60605e,0xf6f5eb,0xb8bab8,0x646565,0x27292a},5);
    CGRect cap=CGRectOffset(CGRectInset(edge,0.78,0.8),0,-0.46);
    CGContextAddEllipseInRect(ctx,cap);CGContextClip(ctx);
    sheen(ctx,cap,NO,(unsigned[]){0xffffff,0xd9dad7,0xa9abab},3);
    stroke(ctx,0x1f2222,1.04);lineSegment(ctx,x,y-6.7,x,y+0.35);
    CGContextRestoreGState(ctx);
}

static void radarGlass(CGContextRef ctx){
    CGFloat cx=CGRectGetMidX(radarScope),cy=CGRectGetMidY(radarScope);
    CGRect rim=CGRectInset(radarScope,-2.4,-2.4);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx,rim);CGContextClip(ctx);
    sheen(ctx,rim,NO,(unsigned[]){0x1a1b1c,0x494a48,0xb1b1ac,0xe1e0db},4);
    fill(ctx,0x121914);CGContextFillEllipseInRect(ctx,CGRectInset(radarScope,-1.15,-1.15));
    CGContextAddEllipseInRect(ctx,radarScope);CGContextClip(ctx);
    CGFloat stops[]={0.032,0.515,0.072,1, 0.008,0.414,0.047,1, 0.003,0.23,0.038,1, 0,0.1,0.018,1};
    CGGradientRef phosphor=CGGradientCreateWithColorComponents(CGBitmapContextGetColorSpace(ctx),
                               stops,(CGFloat[]){0,0.76,0.967,1},4);
    CGPoint centre=CGPointMake(cx,cy);
    CGContextDrawRadialGradient(ctx,phosphor,centre,0,centre,62,0);
    CGGradientRelease(phosphor);
    CGContextSetRGBStrokeColor(ctx,0.01,0.12,0.02,0.16);
    CGContextSetLineWidth(ctx,0.15);
    for(int i=-123;i<=123;i++){
        CGContextMoveToPoint(ctx,cx-62,cy+i*0.5);
        CGContextAddLineToPoint(ctx,cx+62,cy+i*0.5);
    }
    CGContextStrokePath(ctx);
    stroke(ctx,0x002307,0.62);
    for(int i=1;i<=2;i++)CGContextStrokeEllipseInRect(ctx,CGRectInset(radarScope,62-i*20,62-i*20));
    lineSegment(ctx,cx-62,cy,cx+62,cy);
    lineSegment(ctx,cx,cy-62,cx,cy+62);
    // Faint reflection in the upper part of the curved tube.
    CGContextAddEllipseInRect(ctx,CGRectMake(cx-66,cy-81,125,70));
    CGContextClip(ctx);
    CGContextSetAlpha(ctx,0.07);
    enamel(ctx,CGRectMake(cx-62,cy-62,124,54),0,0xf6fff4,0x02652b);
    CGContextRestoreGState(ctx);
}

// Cache the fine grain of the powder-coated case with the instrument.
static void radarFinish(CGContextRef ctx){
    uint32_t seed=17;
    CGContextSaveGState(ctx);
    CGContextSetLineWidth(ctx,0.27);
    for(int i=0;i<14000;i++){
        seed=seed*1664525u+1013904223u;
        CGFloat x=(seed&4095)*WIDTH/4096.,y=((seed>>12)&4095)*HEIGHT/4096.;
        CGFloat v=seed>>31;
        CGContextSetRGBStrokeColor(ctx,v,v,v,0.038);
        lineSegment(ctx,x,y,x+1+((seed>>24)&7),y);
    }
    CGContextRestoreGState(ctx);
}

static void radarPanel(CGContextRef ctx,BOOL german){
    enamel(ctx,CGRectMake(0,0,WIDTH,HEIGHT),0,0xaaa9a6,0x929491);
    radarPlate(ctx,CGRectMake(9,46,156,132));
    radarPlate(ctx,CGRectMake(177,46,98,132));
    radarFinish(ctx);
    // Stamped ventilation slots along three sides of the housing.
    for(int col=0;col<9;col++)for(int row=0;row<65;row++){
        if(row>=5&&row<60&&col<7&&!(col==6&&row<13))continue;
        CGFloat x=172+col*16.1,y=4.2+row*2.99;
        stroke(ctx,0xe5e6e1,1.35);lineSegment(ctx,x,y+0.38,x+8.7,y+0.38);
        stroke(ctx,0x242625,1.22);lineSegment(ctx,x,y,x+8.7,y);
        stroke(ctx,0x080908,0.58);lineSegment(ctx,x,y-0.31,x+8.7,y-0.31);
    }
    CGRect plate=CGRectMake(14,1.45,148,17.4);
    rounded(ctx,CGRectOffset(plate,0.36,0.5),0.73,0x705038,0x6a5240);
    enamel(ctx,plate,0.74,0xfff3d9,0x996c49);
    sheen(ctx,CGRectInset(plate,0.69,0.75),YES,(unsigned[]){0xe0bd9b,0xf7dfbf,0xe9c8a9,0xd4b191},4);
    radarScrew(ctx,23,10,M_PI_2);radarScrew(ctx,153,10,M_PI_2);
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,CGRectGetMidX(plate),0);
    CGContextScaleCTM(ctx,1.34,1);
    words(ctx,@"MK IX.3.2  RADAR",CGRectMake(-44,2.4,88,9.2),10.15,0x1e1a15,YES);
    words(ctx,@"MADE IN JAPAN",CGRectMake(-44,11.9,88,5),4.6,0x271f17,YES);
    CGContextRestoreGState(ctx);
    for(int i=0;i<6;i++)radarLamp(ctx,CGRectMake(14+26*i,23,13,13),YES,i==0||i==4);
    radarWindow(ctx,CGRectMake(189,23.5,66,13),0xbdbfbc,0xd6d5d0);

    radarGlass(ctx);
    radarLamp(ctx,CGRectMake(22,53,15,7),NO,NO);
    radarLamp(ctx,CGRectMake(137,53,15,7),NO,YES);
    for(int i=0;i<3;i++)radarKnob(ctx,27+i*36,191);
    for(int i=0;i<2;i++)radarLamp(ctx,CGRectMake(125+24*i,184.5,13,13),NO,i==0);

    radarWindow(ctx,radarPower,0xdcdedc,0xf7f7f3);
    radarWindow(ctx,radarSpeed,0x242727,0x373a38);
    radarWindow(ctx,radarCourse,0x1c1e1f,0x343737);
    radarWindow(ctx,radarHelm,0xdcdedc,0xf7f7f3);
    for(int i=0;i<4;i++){
        CGFloat x=(CGFloat[]){195,223,235,255}[i];
        enamel(ctx,CGRectMake(x,89.35,6.8,2.2),0.18,0x71240f,0xed5123);
    }
    for(int i=0;i<2;i++)sheen(ctx,CGRectMake(224.5,i?166.4:148,2,5.6),YES,(unsigned[]){0x761b0b,0xf36b32,0x90270b},3);
    for(int i=0;i<2;i++){
        NSString *direction=i?(german?@"ZUR.":@"REV"):(german?@"VOR":@"FWD");
        NSString *side=i?(german?@"STEUERBORD":@"STBD"):(german?@"BACKBORD":@"PORT");
        words(ctx,direction,CGRectMake(179.5,70+i*29,20.5,11),8.65,0x101212,YES);
        words(ctx,side,CGRectMake(186+i*42,167.2,36.5,9),german?6.55:8.25,0x101212,YES);
    }
}

// Extract the three indicator lines from the live instrument bitplanes.
// The mouse, keyboard and simulation therefore all move the same marks.
static void radarMark(CGContextRef ctx,CGRect slot,const uint8_t *indices,int pen,BOOL horizontal){
    for(int k=0;k<(horizontal?slot.size.width:slot.size.height);k++){
        int x=horizontal?slot.origin.x+k:CGRectGetMidX(slot);
        int y=horizontal?CGRectGetMidY(slot):slot.origin.y+k;
        if(indices[y*WIDTH+x]!=pen)continue;
        CGRect bar=slot;
        if(horizontal){bar.origin.x=x;bar.size.width=1;}
        else{bar.origin.y=y;bar.size.height=1;}
        fill(ctx,pen==3?0xf9faf2:0xb76a34);
        CGContextFillRect(ctx,bar);
        break;
    }
}

static void radarSignals(CGContextRef ctx,const Scene *scene,const Canvas *layer,const uint8_t *indices){
    radarMark(ctx,radarPower,indices,1,NO);
    radarMark(ctx,radarSpeed,indices,3,NO);
    radarMark(ctx,radarHelm,indices,1,YES);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx,radarScope);CGContextClip(ctx);
    const CGFloat cx=CGRectGetMidX(radarScope),cy=CGRectGetMidY(radarScope);
    CGContextTranslateCTM(ctx,cx,cy);
    CGFloat dx=scene->radarDX,dy=scene->radarDY,length=hypot(dx,dy);
    if(length>0){
        dx/=length;dy/=length;
        CGContextSaveGState(ctx);
        CGContextRotateCTM(ctx,atan2(dy,dx));
        // A short phosphor afterglow follows the live sweep.
        for(int i=0;i<16;i++){
            CGContextSetRGBFillColor(ctx,0.3,1,0.18,0.23*(1-i/16.));
            CGContextMoveToPoint(ctx,0,0);
            CGContextAddArc(ctx,0,0,62,-0.009*(i+1),-0.009*i,0);
            CGContextFillPath(ctx);
        }
        stroke(ctx,0x52ff41,0.63);lineSegment(ctx,0,0,62,0);
        CGContextRestoreGState(ctx);
    }
    // The radar writes just bit 3. Ignore erased pixels in the old bezel
    // and the beam itself. Preserve the actual extent of the contact.
    CGContextSaveGState(ctx);
    fill(ctx,0x80ff64);
    for(int y=CGRectGetMinY(radarScope);y<CGRectGetMaxY(radarScope);y++)
    for(int x=CGRectGetMinX(radarScope);x<CGRectGetMaxX(radarScope);x++){
        int i=y*WIDTH+x;
        Cell cell=layer->cells[i];
        if(cell.picture!=22||cell.label||!(indices[i]&8)||(cell.original&8))continue;
        CGFloat u=x+0.5-cx,v=y+0.5-cy;
        if(length>0&&u*dx+v*dy>=0&&fabs(u*dy-v*dx)<=0.55)continue;
        CGContextAddEllipseInRect(ctx,CGRectMake(u-0.71,v-0.71,1.42,1.42));
    }
    if(!CGContextIsPathEmpty(ctx)){
        CGColorRef glow=CGColorCreateGenericRGB(0.23,1,0.13,0.95);
        CGContextSetShadowWithColor(ctx,CGSizeZero,1.5*HDScale,glow);
        CGColorRelease(glow);
        CGContextFillPath(ctx);
    }
    CGContextRestoreGState(ctx);
    // Own ship is printed on the original instrument, not a live echo.
    CGPoint hull[]={{0,-6.2},{2,-4.4},{2,5.25},{-2,5.25},{-2,-4.4}};
    CGContextAddLines(ctx,hull,5);
    CGContextClosePath(ctx);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    stroke(ctx,0xfffef3,0.85);fill(ctx,0x101715);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    CGContextRestoreGState(ctx);
}

static void instrument(CGContextRef ctx,int id,BOOL german){
    if(id==21){radarPanel(ctx,german);return;}
    fill(ctx,id==7?0x774433:0x0c2135);
    CGContextFillRect(ctx,CGRectMake(0,0,320,200));
    if(id==1){
        fuelPanel(ctx,german);
    }else if(id==7){
        // The plot and title have their own colours in the statistics artwork.
        CGContextSaveGState(ctx);
        castShadow(ctx,1.3,1.6,1.5,0.55);
        rounded(ctx,CGRectMake(49,49,202,102),1,0x668888,0xb8c3ad);
        rounded(ctx,CGRectMake(72,31,157,15.5),1,0xaa8877,0xdac0a5);
        CGContextRestoreGState(ctx);
        stroke(ctx,0x005555,0.48);
        for(int x=50;x<=250;x+=10){
            CGContextMoveToPoint(ctx,x,50);
            CGContextAddLineToPoint(ctx,x,150);
        }
        for(int y=50;y<=150;y+=10){
            CGContextMoveToPoint(ctx,50,y);
            CGContextAddLineToPoint(ctx,250,y);
        }
        CGContextStrokePath(ctx);
        CGContextSaveGState(ctx);
        castShadow(ctx,0.6,0.8,0.6,0.72);
        for(int i=0;i<3;i++){
            NSString *t=i==2?(german?@"Heute":@"Today"):[NSString stringWithFormat:@"%d %@",i*100-200,german?@"Tage":@"days"];
            words(ctx,t,CGRectMake(51+i*100,154,58,14),8.5,0xffe7bc,NO);
        }
        dialText(ctx,@"Max.",254,47,38,12);dialText(ctx,@"Min.",254,138,38,12);
        CGContextRestoreGState(ctx);
    }
}

// Inner edge of the metal frame in the 1586 x 992 bridge illustration.
// Keep this in top-left coordinates for both the map and its moving symbols.
static const CGRect bridgeMap={{21.0*WIDTH/1586,78.0*HEIGHT/992},
                               {1177.0*WIDTH/1586,627.0*HEIGHT/992}};
static const CGRect mapCoordinates={{5,16},{243,126}};

static void clipMap(CGContextRef ctx,CGRect box){
    CGPathRef path=CGPathCreateWithRoundedRect(box,2.2,2.2,NULL);
    CGContextAddPath(ctx,path);
    CGContextClip(ctx);
    CGPathRelease(path);
}

static CGContextRef artworkContext(Artwork art,CGColorSpaceRef space){
    if(!art.data)return NULL;
    int width=art.width*HDScale,height=art.height*HDScale;
    CGContextRef ctx=CGBitmapContextCreate(art.data,width,height,8,width*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    if(ctx){
        CGContextScaleCTM(ctx,HDScale,HDScale);
        CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    }
    return ctx;
}

// The globe needs a complete rectangular texture, including the corners
// hidden by the frame on the bridge.
static Artwork loadWorldMap(NSString *folder,CGColorSpaceRef space,Artwork bridge){
    CGImageRef map=imageFile(folder,@"world.png");
    if(!map)return (Artwork){0};
    CGContextRef ctx=artworkContext(bridge,space);
    if(ctx){
        CGRect box=bridgeMap;
        box.origin.y=bridge.height-CGRectGetMaxY(bridgeMap);
        clipMap(ctx,box);
        CGContextDrawImage(ctx,box,map);
        CGContextRelease(ctx);
    }
    int w=mapCoordinates.size.width,h=mapCoordinates.size.height;
    Artwork atlas={calloc(w*h*HDScale*HDScale,4),w,h};
    ctx=artworkContext(atlas,space);
    if(ctx){
        CGContextDrawImage(ctx,CGRectMake(0,0,w,h),map);
        CGContextRelease(ctx);
    }else{
        free(atlas.data);
        atlas=(Artwork){0};
    }
    CGImageRelease(map);
    return atlas;
}

// Draw the title in the sign's own coordinates. It then moves with the
// hoist, and its transparent outside edge and the ropes stay intact.
static void signCaptions(CGContextRef ctx,int height){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,0,height);
    CGContextScaleCTM(ctx,1,-1);
    CGContextSetShadow(ctx,CGSizeMake(0,-0.65),0.8);
    words(ctx,@"PORTS",CGRectMake(18,92,88,24),23.8,0xffe6b7,YES);
    words(ctx,@"OF CALL",CGRectMake(15,115,94,23),21.8,0xffe6b7,YES);
    stroke(ctx,0xe4b365,0.65);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGContextMoveToPoint(ctx,30,144);CGContextAddLineToPoint(ctx,55,144);
    CGContextMoveToPoint(ctx,69,144);CGContextAddLineToPoint(ctx,94,144);
    CGContextMoveToPoint(ctx,62,141);CGContextAddLineToPoint(ctx,62,148);
    CGContextMoveToPoint(ctx,59.7,142.3);CGContextAddLineToPoint(ctx,64.3,142.3);
    CGContextMoveToPoint(ctx,57.8,144);
    CGContextAddCurveToPoint(ctx,59,149,65,149,66.2,144);
    CGContextStrokePath(ctx);
    CGContextStrokeEllipseInRect(ctx,CGRectMake(61,139,2,2));
    words(ctx,@"Rolf-Dieter Klein",CGRectMake(18,151,88,12),9.2,0xffedcd,YES);
    words(ctx,@"Martin Ulrich",CGRectMake(18,163,88,12),9.2,0xffedcd,YES);
    CGContextRestoreGState(ctx);
}

// Paint the names into the background once, behind the ropes and cargo.
static void dockLettering(CGContextRef ctx){
    // Align the name with the upper hull plate, just aft of the anchor.
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,274.5,HEIGHT-103.8);
    CGContextScaleCTM(ctx,1,-1);
    CGContextConcatCTM(ctx,CGAffineTransformMake(1.09,-0.092,-0.035,1,0,0));
    CGContextSetAlpha(ctx,0.90);
    words(ctx,@"AEGIS",CGRectMake(-9.8,-3.15,19.6,6.3),6.05,0xfff7e6,YES);
    CGContextRestoreGState(ctx);

    // Follow the slope of the warehouse boards and let the wood grain show.
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,217,HEIGHT-94.4);
    CGContextScaleCTM(ctx,1,-1);
    CGContextConcatCTM(ctx,CGAffineTransformMake(0.94,-0.034,-0.012,1,0,0));
    CGContextSetAlpha(ctx,0.88);
    castShadow(ctx,0.08,0.18,0.26,0.65);
    words(ctx,@"WORLD",CGRectMake(-14,-5.7,28,5.6),6.1,0xfff7df,YES);
    words(ctx,@"SHIPPING",CGRectMake(-14,0,28,5.6),6.1,0xfff7df,YES);
    CGContextRestoreGState(ctx);
}

static CGImageRef tightImage(CGImageRef image);
// Each illustration has its own canvas. Draw directly into the target
// at display resolution, keeping all labels live and localizable.
static void illustration(CGContextRef ctx,NSString *folder,NSString *name,CGRect target,BOOL trim){
    CGImageRef image=imageFile(folder,name);
    if(!image)return;
    if(trim)image=tightImage(image);
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,target.origin.x,CGRectGetMaxY(target));
    CGContextScaleCTM(ctx,1,-1);
    CGContextDrawImage(ctx,CGRectMake(0,0,target.size.width,target.size.height),image);
    CGContextRestoreGState(ctx);
    CGImageRelease(image);
}
static void screenCaptions(CGContextRef ctx,NSString *folder,int id,BOOL german){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,0,HEIGHT);
    CGContextScaleCTM(ctx,1,-1);
    enamel(ctx,CGRectMake(0,0,320,11.4),1.4,0x142e47,0x06121e);
    stroke(ctx,0xe5bd73,0.5);
    CGContextMoveToPoint(ctx,0,11.5);
    CGContextAddLineToPoint(ctx,320,11.5);
    CGContextStrokePath(ctx);
    illustration(ctx,folder,@"bridge/emblem.png",CGRectMake(9,0.5,33,10.4),YES);
    CGContextSetShadow(ctx,CGSizeMake(0,-0.38),0.45);
    words(ctx,@"Ports of Call",CGRectMake(45,0.5,75,9.5),9.9,0xffefcf,YES);
    if(id==0){
        rounded(ctx,CGRectInset(bridgeMap,-1.7,-1.7),3.7,0x213449,0x65819a);
        rounded(ctx,CGRectInset(bridgeMap,-0.8,-0.8),3,0x08121e,0x07121b);
        NSArray *titles=german?@[@"GLOBUS",@"BÜRO",@"SCHIFFSMAKLER"]:@[@"GLOBE",@"OFFICE",@"SHIP BROKER"];
        NSArray *icons=@[@"bridge/globe.png",@"bridge/office.png",@"bridge/broker.png"];
        const CGRect boxes[]={{{268,16.3},{28.5,28.5}},{{258.5,61.2},{48,27}},{{251,107.8},{63,20}}};
        for(int i=0;i<3;i++){
            CGFloat y=14.3+i*44;
            panelFrame(ctx,CGRectMake(247,y,70.5,41.4),NO);
            illustration(ctx,folder,icons[i],boxes[i],YES);
            words(ctx,titles[i],CGRectMake(252,y+30.2,60.5,9),i==2?7.2:7.7,0xffefcf,YES);
        }
        enamel(ctx,CGRectMake(0,146.8,320,53.2),0,0x35485a,0x06121b);
    }else{
        stroke(ctx,0xe3bb75,0.55);
        CGContextStrokeRect(ctx,CGRectMake(3,15,314,181.5));
        words(ctx,german?@"Entwickelt von":@"Developed by",CGRectMake(80,21,160,19),13,0xffefcf,YES);
        for(int i=0;i<2;i++){
            CGRect box=CGRectMake(i?174:56,136,92,24);
            CGRect portrait=CGRectMake(box.origin.x+5,48,82,82);
            rounded(ctx,CGRectInset(portrait,-1.6,-1.6),2,0x8e5525,0xf4ca70);
            rounded(ctx,CGRectInset(portrait,-0.5,-0.5),0.7,0x231404,0xffdf96);
            illustration(ctx,folder,i?@"scenes/ulrich.jpg":@"scenes/klein.jpg",portrait,NO);
            words(ctx,i?@"Martin Ulrich":@"Rolf-Dieter Klein",CGRectMake(box.origin.x,136,92,13),9.6,0xffefcf,YES);
            NSString *alias=i?@"Beethoven":@"Sparks";
            words(ctx,[NSString stringWithFormat:german?@"„%@“":@"“%@”",alias],CGRectMake(box.origin.x,149,92,10),8.1,0xffd383,YES);
        }
        words(ctx,german?@"Weitere Grafiken von R. E. La Barre und J. D. Sachs":@"Additional graphics by R. E. La Barre and J. D. Sachs",CGRectMake(32,168,256,15),8.5,0xffefcf,YES);
    }
    CGContextRestoreGState(ctx);
}

// The PNGs contain a single subject each. Only transparent padding is
// trimmed, never a color range: white railings are opaque ship detail.
static CGImageRef tightImage(CGImageRef image){
    if(!image)return NULL;
    int w=(int)CGImageGetWidth(image),h=(int)CGImageGetHeight(image);
    CGContextRef mask=CGBitmapContextCreate(NULL,w,h,8,w,NULL,(CGBitmapInfo)kCGImageAlphaOnly);
    if(!mask)return image;
    CGContextDrawImage(mask,CGRectMake(0,0,w,h),image);
    const uint8_t *alpha=CGBitmapContextGetData(mask);
    int left=w,top=h,right=-1,bottom=-1;
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        if(alpha[y*w+x]<20)continue;
        left=MIN(x,left);right=MAX(x,right);
        top=MIN(y,top);bottom=MAX(y,bottom);
    }
    CGContextRelease(mask);
    if(right<left)return image;
    CGRect box=CGRectIntersection(CGRectMake(0,0,w,h),CGRectMake(left-2,top-2,right-left+5,bottom-top+5));
    CGImageRef crop=CGImageCreateWithImageInRect(image,box);
    if(!crop)return image;
    CGImageRelease(image);
    return crop;
}

// CoreGraphics writes premultiplied RGBA in byte order. The destination
// is an opaque scene. Preserve partially covered pixels at every scale.
static inline uint32_t over(uint32_t src,uint32_t dst){
    unsigned a=src>>24;
    if(!a)return dst;
    if(a==255)return src;
    unsigned inv=255-a;
    unsigned rb=(dst&0xff00ff)*inv+0x800080;
    unsigned g=(dst&0xff00)*inv+0x8000;
    rb=((rb+((rb>>8)&0xff00ff))>>8)&0xff00ff;
    g=((g+((g>>8)&0xff00))>>8)&0xff00;
    return 0xff000000|(src+rb+g);
}
static Artwork renderImage(CGImageRef img,int w,int h,CGColorSpaceRef space,float angle){
    if(!img)return (Artwork){0};
    Artwork art={calloc(w*h*HDScale*HDScale,4),w,h};
    CGContextRef ctx=artworkContext(art,space);
    if(!ctx){free(art.data);return (Artwork){0};}
    CGContextTranslateCTM(ctx,w*0.5,h*0.5);
    CGContextRotateCTM(ctx,angle);
    CGFloat dy=0.5*fabs(sin(angle))*w;
    CGContextDrawImage(ctx,CGRectMake(-w*0.5,-h*0.5+dy,w,h-2*dy),img);
    CGContextRelease(ctx);
    return art;
}

static Artwork loadArtwork(NSString *folder,int id,int w,int h,CGColorSpaceRef space,BOOL german){
    NSString *name=nil;
    if(id==0||id==8)name=@"scenes/chart.jpg";
    else if(id>=26&&id<=32)name=[NSString stringWithFormat:@"ships/%d.png",id];
    else if(id==33||id==34)name=[NSString stringWithFormat:@"scenes/%d.png",id];
    else if(id!=1&&id!=7&&id!=21)name=[NSString stringWithFormat:@"scenes/%d.jpg",id];
    CGImageRef img=name?imageFile(folder,name):NULL;
    if(name&&!img)return (Artwork){0};
    Artwork art={calloc(w*h*HDScale*HDScale,4),w,h};
    CGContextRef ctx=artworkContext(art,space);
    if(!ctx){free(art.data);if(img)CGImageRelease(img);return (Artwork){0};}
    if(!img){
        CGContextTranslateCTM(ctx,0,h);
        CGContextScaleCTM(ctx,1,-1);
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
        instrument(ctx,id,german);
        [NSGraphicsContext restoreGraphicsState];
    }else{
        if(id>=26&&id<=34)img=tightImage(img);
        CGRect destination=CGRectMake(0,0,w,id==6?185:h);
        // The large broker offers begin against the left edge of the
        // screen. Leave room both there and before the price at x=230.
        if(id>=26&&id<=28){
            CGFloat length=MIN(214,w-8);
            CGFloat height=h*length/w;
            destination=CGRectMake(7,(h-height)*0.5,length,height);
        }
        if(id>=26&&id<=32){
            // Reserve room inside the sprite for a soft contact shadow.
            destination=CGRectInset(destination,1.8,1.35);
            destination.origin.y+=1;
            castShadow(ctx,0.82,1.28,1.05,0.58);
        }
        CGContextDrawImage(ctx,destination,img);
        if(id==0||id==8)screenCaptions(ctx,folder,id,german);
        if(id==9)dockLettering(ctx);
        if(id==34){
            // The enamel in the PNG has alpha values of 252..254.
            // Back the solid plate only, keeping the open rigging intact.
            CGContextSaveGState(ctx);
            CGContextSetBlendMode(ctx,kCGBlendModeDestinationOver);
            CGPathRef backing=CGPathCreateWithRoundedRect(CGRectMake(3,3,w-6,h-85),8,8,NULL);
            CGContextAddPath(ctx,backing);
            fill(ctx,0x07192b);
            CGContextFillPath(ctx);
            CGPathRelease(backing);
            CGContextRestoreGState(ctx);
            signCaptions(ctx,h);
        }

    }
    CGContextRelease(ctx);
    if(img)CGImageRelease(img);
    return art;
}

// A source rectangle in the Classic game identifies a piece. Keep just
// the lookup here. Each HD piece has an independent image buffer.
typedef struct {
    Artwork image;
    int x,y;
} Piece;
enum { FirstDock=-16, LastDock=58, DockCount=LastDock-FirstDock+1 };
static void registerPiece(Piece *pieces,uint8_t *lookup,int key,Artwork image,int x,int y){
    pieces[key]=(Piece){image,x,y};
    for(int v=MAX(y,0);v<MIN(HEIGHT,y+image.height);v++)
        for(int u=MAX(x,0);u<MIN(WIDTH,x+image.width);u++)
            lookup[v*WIDTH+u]=key+1;
}

static Artwork dockObject(CGImageRef img,int w,int h,CGColorSpaceRef space,int turns){
    Artwork part={calloc(w*h*HDScale*HDScale,4),w,h};
    CGContextRef ctx=artworkContext(part,space);
    if(!ctx){free(part.data);return (Artwork){0};}
    CGContextTranslateCTM(ctx,w/2.,h/2.);
    CGContextSetShadow(ctx,CGSizeMake(0.55,-0.75),0.7);
    CGContextRotateCTM(ctx,turns*M_PI/2);
    if(turns&1){int t=w;w=h;h=t;}
    CGContextDrawImage(ctx,CGRectMake(-w*0.47,-h*0.44,w*0.94,h*0.88),img);
    CGContextRelease(ctx);
    return part;
}
static void loadDocks(Machine *m,NSString *folder,CGColorSpaceRef space,Piece *pieces,uint8_t *lookup){
    enum { Warehouse,Shed,Tank,Crane,Truck,Car,Tree,Container,PropCount };
    NSArray *names=@[@"warehouse",@"shed",@"tank",@"crane",@"lorry",@"car",@"tree",@"container"];
    CGImageRef images[PropCount]={0};
    for(int n=FirstDock;n<=LastDock;n++){
        // The game's harbour placement records use inclusive end points.
        uint32_t entry=A4-0x14b2+16*n;
        int x=L(entry),y=L(entry+4),w=L(entry+8)-x+1,h=L(entry+12)-y+1;
        if(x<0||y<0||w<1||h<1||w>WIDTH-x||h>HEIGHT-y)continue;
        int kind=Container,turns=0;
        if(n<0){
            kind=(n==-9||n==-8)?Tank:(n==-16||n==-15||n==-11)?Warehouse:Shed;
        }else if(n==0||n==1)kind=Warehouse;
        else if(n>=2&&n<=5){kind=Crane;turns=n==2?2:n==3?0:n==4?1:3;}
        else if(n==6||n==8||n==9||n==32||n==33||n==58)kind=Tree;
        else if(n==10||n==11||n==12||(n>=18&&n<=25))kind=Truck;
        else if((n>=13&&n<=17)||(n>=26&&n<=28))kind=Car;
        else if(n==42)kind=Tank;
        else if(n==53||n==54||n==55||n==56)kind=Truck;
        if(kind!=Crane&&h>w)turns=1;
        if(!images[kind])images[kind]=tightImage(imageFile(folder,[NSString stringWithFormat:@"harbour/%@.png",names[kind]]));
        CGImageRef img=images[kind];
        if(!img)continue;
        Artwork item=dockObject(img,w,h,space,turns);
        registerPiece(pieces,lookup,n-FirstDock,item,x,y);
    }
    for(int i=0;i<PropCount;i++)if(images[i])CGImageRelease(images[i]);
}

// The waterline stays in screen space while the hull pitches. Only the
// submerged part loses red light and takes on the colour of the water.
static void submergeHull(CGContextRef ctx,CGImageRef hull,SeaSprite box,unsigned tick){
    // The keel starts three game pixels below the surface. Both poses
    // use the same pivot as the vessel settles onto the seabed.
    const CGFloat waterline=74,keel=waterline+3,bottom=181;
    CGFloat depth=box.y+box.h-keel,clearance=bottom-box.y-box.h;
    CGFloat turn=MAX(0,MIN(1,MIN(depth/10,clearance/12)));
    CGFloat pitch=0.078*turn*turn*(3-2*turn);
    CGRect rect=CGRectMake(-box.w*0.5,-box.h*0.5,box.w,box.h);
    CGAffineTransform pose=CGAffineTransformMakeTranslation(box.x+box.w*0.5,box.y+box.h*0.5);
    pose=CGAffineTransformScale(CGAffineTransformRotate(pose,pitch),1,-1);
    CGContextSaveGState(ctx);
    if(clearance<10){
        CGContextSetRGBFillColor(ctx,0,0.02,0.05,0.45*(10-clearance)/10);
        CGContextFillEllipseInRect(ctx,CGRectMake(box.x+1,bottom-2,box.w-2,3.8));
    }
    CGContextConcatCTM(ctx,pose);
    CGContextDrawImage(ctx,rect,hull);
    CGContextClipToMask(ctx,rect,hull);
    CGContextConcatCTM(ctx,CGAffineTransformInvert(pose));

    // Keep a small moving crest at the intersection with the surface.
    if(box.y<waterline+6){
        CGMutablePathRef wave=CGPathCreateMutable();
        CGFloat phase=tick*0.095;
        CGPathMoveToPoint(wave,NULL,box.x-3,waterline);
        for(int x=box.x-2;x<=box.x+box.w+3;x++){
            CGFloat y=waterline+0.38*sin(x*0.36+phase)+0.16*sin(x*1.1-phase);
            CGPathAddLineToPoint(wave,NULL,x,y);
        }
        CGContextAddPath(ctx,wave);
        CGContextSetRGBStrokeColor(ctx,0.69,0.98,1,0.65);
        CGContextSetLineWidth(ctx,0.48);
        CGContextStrokePath(ctx);
        CGPathAddLineToPoint(wave,NULL,box.x+box.w+3,HEIGHT);
        CGPathAddLineToPoint(wave,NULL,box.x-3,HEIGHT);
        CGContextAddPath(ctx,wave);
        CGContextClip(ctx);
        CGPathRelease(wave);
    }
    const CGFloat stops[]={0,0.03,0.38,1};
    const CGFloat absorption[]={
        0.81,0.98,1,1,   0.48,0.88,0.96,1,
        0.27,0.73,0.91,1, 0.15,0.51,0.72,1
    };
    CGGradientRef tint=CGGradientCreateWithColorComponents(CGBitmapContextGetColorSpace(ctx),absorption,stops,4);
    CGContextSetBlendMode(ctx,kCGBlendModeMultiply);
    CGContextDrawLinearGradient(ctx,tint,CGPointMake(0,waterline),CGPointMake(0,bottom),
                                kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(tint);
    CGContextSetBlendMode(ctx,kCGBlendModeNormal);
    CGContextSetRGBFillColor(ctx,0.015,0.39,0.54,0.22);
    CGContextFillRect(ctx,CGRectMake(0,0,WIDTH,HEIGHT));
    CGContextRestoreGState(ctx);
}

static void airBubble(CGContextRef ctx,SeaSprite b){
    CGFloat x=b.x+b.w*0.5,y=b.y+b.h*0.5,r=0.25*b.h+0.12;
    CGRect rim=CGRectMake(x-r,y-r,2*r,2*r);
    CGContextSetRGBFillColor(ctx,0.12,0.65,0.92,0.18);
    CGContextSetRGBStrokeColor(ctx,0.70,0.97,1,0.79);
    CGContextSetLineWidth(ctx,0.22);
    CGContextFillEllipseInRect(ctx,rim);
    CGContextStrokeEllipseInRect(ctx,rim);
    CGContextSetRGBFillColor(ctx,0.93,1,1,0.96);
    CGContextFillEllipseInRect(ctx,CGRectMake(x-r*0.68,y-r*0.76,r*0.75,r*0.63));
}

static void dolphinPod(CGContextRef ctx,CGImageRef dolphin,int x,int y){
    const CGPoint offsets[]={{2,3},{35,7},{48,15},{70,12}};
    for(int i=0;i<4;i++){
        CGFloat phase=x*0.087+i*2.1;
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx,x+offsets[i].x+15.5,y+offsets[i].y+4.5+0.8*sin(phase));
        CGContextRotateCTM(ctx,0.09*cos(phase));
        CGContextScaleCTM(ctx,1,-1);
        CGContextSetAlpha(ctx,0.82);
        CGContextDrawImage(ctx,CGRectMake(-15.5,-4.5,31,9),dolphin);
        CGContextRestoreGState(ctx);
    }
}

static uint32_t *artPixel(Artwork art,int u,int v){
    if(!art.data||u<0||v<0||u>=art.width||v>=art.height)return NULL;
    return art.data+(v*art.width*HDScale+u)*HDScale;
}
enum { GlobeSize=200, GlobeRadius=96 };

// Project the HD relief map onto the same orthographic globe as the game.
// The original bitmap still supplies the interaction and clipping masks.
static void renderGlobe(Artwork globe,Artwork atlas,int longitude,int latitude){
    if(!globe.data||!atlas.data)return;
    const float radians=M_PI/180.0f;
    float sinLat=sinf(latitude*radians),cosLat=cosf(latitude*radians);
    const int size=GlobeSize*HDScale;
    const int width=atlas.width*HDScale,height=atlas.height*HDScale;
    for(int y=0;y<size;y++)for(int x=0;x<size;x++){
        float dx=(x+0.5f-size/2)/(float)(GlobeRadius*HDScale);
        float dy=(size/2-y-0.5f)/(float)(GlobeRadius*HDScale);
        float r2=dx*dx+dy*dy;
        uint32_t *dst=globe.data+y*size+x;
        if(r2>1.0f){*dst=color(0x10263a);continue;}
        float z=sqrtf(1-r2);
        float lat=asinf(fmaxf(-1,fminf(1,dy*cosLat+z*sinLat)))/radians;
        float lon=atan2f(dx,z*cosLat-dy*sinLat)/radians+longitude;
        float u=(lon+180)/360;
        u-=floorf(u);
        float v=(90-lat)/180;
        int tx=MIN((int)(width*u),width-1);
        int ty=MIN((int)(height*v),height-1);
        uint32_t c=atlas.data[ty*width+tx];
        float intensity=0.56f+0.5f*z-0.31f*dx+0.25f*dy;
        float glint=fmaxf(0,0.67f*z-0.48f*dx+0.56f*dy);
        int silver=25*powf(glint,10);
        int red=(c&255)*intensity+silver,green=(c>>8&255)*intensity+silver,blue=(c>>16&255)*intensity+silver;
        float parallel=fabsf(remainderf(lat,20));
        float meridian=fabsf(remainderf(lon,20))*cosf(lat*radians);
        float line=fminf(parallel,meridian);
        float grid=fmaxf(0,1-line*2.7f)*0.55f;
        red=red*(1-grid)+grid*246;
        green=green*(1-grid)+grid*205;
        blue=blue*(1-grid)+grid*135;
        *dst=rgba(MIN(red,255),MIN(green,255),MIN(blue,255));
    }
}

// Locations on the illustrated 1729 x 910 HD/world.png, indexed by the
// game's port numbers. Use the same point for a home port and a ship there.
static const CGPoint ports[]={
        [ 1]={ 821,204}, // London
        [ 2]={ 844,201}, // Rotterdam
        [ 3]={ 863,194}, // Hamburg
        [ 4]={ 851,253}, // Marseilles
        [ 5]={ 936,281}, // Piraeus
        [ 6]={ 885,695}, // Cape Town
        [ 7]={ 811,450}, // Lagos
        [ 8]={1092,360}, // Jebel Dhanna
        [ 9]={ 481,255}, // New York
        [10]={1414,378}, // Hong Kong
        [11]={ 226,250}, // San Francisco
        [12]={ 602,604}, // Rio de Janeiro
        [13]={1581,702}, // Sydney
        [14]={1543,306}, // Tokyo
        [15]={ 248,206}, // Vancouver
        [16]={ 430,549}, // Lima
        [17]={ 524,666}, // Buenos Aires
        [18]={ 103,103}, // Point Hope
        [19]={1069,328}, // Basrah
        [20]={  97,348}, // Pearl Harbor
        [21]={ 745,458}, // Monrovia
        [22]={ 420,425}, // Panama
        [23]={1349,493}, // Singapore
        [24]={1017,538}, // Dar es Salaam
        [25]={ 969,324}, // Alexandria
        [26]={1167,372}, // Karachi
        [27]={1278,377}, // Calcutta
        [28]={ 355,312}, // Houston
};

static CGPoint globeMarkerPoint(CGPoint center,const Scene *scene){
    GlobeMarker marker=scene->globeMarker;
    if(marker.port<=0||(size_t)marker.port>=sizeof(ports)/sizeof(ports[0]))
        return CGPointMake(marker.x,marker.y);
    // Forward orthographic projection, inverse of renderGlobe.
    CGPoint location=ports[marker.port];
    double delta=(location.x/1729.0*360-180-scene->longitude)*M_PI/180;
    double lat=(90-location.y/910.0*180)*M_PI/180;
    double tilt=scene->latitude*M_PI/180;
    double dx=cos(lat)*sin(delta);
    double dy=cos(tilt)*sin(lat)-sin(tilt)*cos(lat)*cos(delta);
    return CGPointMake(center.x+GlobeRadius*dx,center.y-GlobeRadius*dy);
}

static uint32_t recolor(uint32_t raw){
    int r=raw&255,g=raw>>8&255,b=raw>>16&255;
    if(r>175&&g<85&&b<80)return color(0x632923);
    if(b>r+70&&b>g+55)return color(0x185477);
    if(r>175&&g>88&&b<85)return color(0x704726);
    if(r>130&&g>100&&b<130)return color(0x203b50);
    if(r>100&&g>90&&b>75&&r>=b)return color(r>190?0x10263a:0x193849);
    if(r==g&&g==b)return color(r<25?0x030c14:r<120?0x10283b:0x21394b);
    if(g>r+30&&g>b+20)return color(0x177154);
    return rgba(r*3/4+5,g*3/4+13,b*3/4+19);
}

typedef enum { PanelNone, PanelHeader, PanelStrip, PanelNotice, PanelDialog, PanelPiracy, PanelOfficeStatus, PanelEmptyFleet } PanelStyle;
// A short native notice can use one to three complete lines. Use the
// actual button as its lower edge, since localized requesters differ in width.
static void noticeLines(CGContextRef ctx,Panel p,int buttonY,NSString *title,NSString *body,NSString *hint){
    CGFloat height=buttonY-p.y;
    CGFloat pitch=16,width=p.w-18;
    CGFloat top=p.y+(height-pitch*(1+(body!=nil)+(hint!=nil)))*0.5;
    CGRect r=CGRectMake(p.x+9,top,width,pitch);
    NSString *translated=gameText(title);
    NSDictionary *attrs=@{NSFontAttributeName:hdFont(10,YES)};
    CGFloat length=[translated sizeWithAttributes:attrs].width;
    if(!body&&length>width*1.12&&height>=36){
        // Fit a single long warning in two balanced lines. The typesetter
        // also knows the allowed line breaks in Japanese and Chinese.
        NSAttributedString *text=[[NSAttributedString alloc] initWithString:translated attributes:attrs];
        CTTypesetterRef ts=CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)text);
        CFIndex split=CTTypesetterSuggestLineBreak(ts,0,MIN(width,length*0.59));
        CFRelease(ts);
        if(split>0&&split<translated.length){
            r.origin.y-=pitch/2;
            for(int part=0;part<2;part++){
                NSString *line=part?[translated substringFromIndex:split]:[translated substringToIndex:split];
                line=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                typeset(ctx,line,CGRectOffset(r,0,part*pitch),9.6,0xfff6df,NSTextAlignmentLeft,YES,-2,YES);
            }
            return;
        }
    }
    rowText(ctx,title,r,10,0xfff6df,YES,NO);
    if(body)rowText(ctx,body,CGRectOffset(r,0,pitch),9.2,0xfff6df,NO,NO);
    if(hint)rowText(ctx,hint,CGRectOffset(r,0,2*pitch),9.2,0xfff6df,NO,NO);
}

static unsigned stormInk(const Game *g);

// The original paragraphs are already split to fit a bitmap font. Use the
// first message resource to identify these notices in either language.
static int formattedNotice(CGContextRef ctx,Game *g,Canvas *layer,const PanelStyle *styles,const uint16_t *visible){
    Machine *m=&g->cpu;
    uint32_t ok=L(WINDOW+62);
    if(!ok||W(ok+38)!=301)return 0;
    for(int i=1;i<=g->scene->labelCount;i++){
        Label *s=&g->scene->labels[i-1];
        if(!visible[i]||s->h!=13||(unsigned)s->x>=WIDTH||(unsigned)s->y>=HEIGHT)continue;
        int owner=layer->cells[s->y*WIDTH+s->x].panel;
        if(styles[owner]!=PanelDialog)continue;
        Panel p=g->scene->panels[owner-1];
        if(s->x!=p.x+10||s->y!=p.y+5)continue;
        BOOL de=g->german;
        CGFloat x=p.x+11,y=p.y,w=p.w-22;
        unsigned gold=0xffd18a,paper=0xfff3dd;
        NSString *title=nil,*body=nil,*hint=nil;
        // Each message consists of a fixed set of lines with no ship or
        // price arguments. Keep "over" (end of transmission) unambiguous.
        BOOL outbreak=!strcmp(s->text,str(localized(g,0x1f1ba)));
        BOOL gale=layer->cells[0].picture==21&&!strcmp(s->text,str(localized(g,0x1eaf8)));
        if(outbreak||gale){
            NSArray<NSString *> *lines;
            if(outbreak){
                lines=de?@[@"Seuche an Bord",@"Das Schiff steht unter Quarantäne.",
                           @"Die Hygiene an Bord ist mangelhaft.",@"Der Kapitän ist erkrankt.",@"Das Trinkwasser wird knapp."]:
                         @[@"Outbreak on board",@"The ship is under quarantine.",
                           @"Sanitation on board is poor.",@"The captain is ill.",@"Drinking water is running low."];
            }else{
                lines=de?@[@"Orkanartiger Sturm",@"Windstärke 11, rechtsdrehend.",@"Fast keine Sicht.",
                           @"Die Maschinen laufen auf voller Kraft.",@"Das Schiff kommt nicht voran."]:
                         @[@"Violent storm",@"Force 11 winds, veering.",@"Visibility near zero.",
                           @"The engines are at full power.",@"The ship is making no headway."];
            }
            CGFloat pitch=MIN(16,(sx(ok+6)-y-6)/lines.count);
            CGFloat top=y+(sx(ok+6)-y-pitch*lines.count)/2;
            for(NSUInteger j=0;j<lines.count;j++)
                rowText(ctx,lines[j],CGRectMake(x,top+j*pitch,w,pitch),j?9.5:10.8,
                        gale?stormInk(g):(j?paper:gold),j==0,NO);
            return owner;
        }
        if(!strcmp(s->text,str(localized(g,0x1068a)))){
            title=de?@"Spielstand laden?":@"Load a saved game?";
        }else if(!strcmp(s->text,str(localized(g,0x10496)))){
            title=de?@"Anmeldung unvollständig":@"Registration incomplete";
            body=de?@"Bitte geben Sie Ihren Namen und die Firma an.":@"Enter your name and company.";
        }else if(!strcmp(s->text,str(localized(g,0x178de)))){
            title=de?@"Bitte geben Sie dem Schiff einen Namen.":@"Please name your ship.";
        }else if(!strcmp(s->text,str(localized(g,0x17904)))){
            title=de?@"Anzahlung zu hoch":@"Down payment too high";
            body=de?@"Insgesamt sind höchstens 100 % möglich.":@"The total cannot exceed 100%.";
            hint=de?@"Wählen Sie einen kleineren Prozentsatz.":@"Enter a smaller percentage.";
        }else if(!strcmp(s->text,str(localized(g,0x1828e)))){
            title=de?@"Für dieses Schiff ist keine Hypothek möglich.":@"This ship cannot be mortgaged.";
        }else if(!strcmp(s->text,str(localized(g,0x182be)))){
            title=de?@"Auf diesem Schiff liegt keine Hypothek.":@"This ship has no mortgage.";
        }else if(!strcmp(s->text,str(localized(g,0x183e4)))){
            title=de?@"Kredit abgelehnt":@"Loan declined";
            body=de?@"Ihr Status ist noch zu niedrig.":@"You need a higher status.";
        }else if(!strcmp(s->text,str(localized(g,0x18520)))){
            title=de?@"Kreditlimit überschritten":@"Credit limit exceeded";
            body=de?@"Bitte Betrag verringern.":@"Enter a smaller amount.";
        }else if(!strcmp(s->text,str(localized(g,0x1854c)))){
            title=de?@"Sie haben keinen offenen Kredit.":@"No loan to repay.";
        }else if(!strcmp(s->text,str(localized(g,0x1e742)))){
            title=de?@"Keine Fracht gebucht":@"No cargo booked";
            body=de?@"Wählen Sie zuerst „Charter“.":@"Choose a charter first.";
        }else if(!strcmp(s->text,str(localized(g,0x1e876)))){
            title=de?@"Geben Sie einen positiven Prozentsatz ein.":@"Enter a positive percentage.";
        }else if(!strcmp(s->text,str(localized(g,0x1e8ae)))){
            title=de?@"Reparaturumfang zu groß":@"Repair limit exceeded";
            body=de?@"Der Zustand kann höchstens 100 % erreichen.":@"Ship condition cannot exceed 100%.";
            hint=de?@"Wählen Sie einen kleineren Prozentsatz.":@"Enter a smaller percentage.";
        }else if(!strcmp(s->text,str(localized(g,0x18372)))){
            title=de?@"Tilgungsbetrag zu hoch":@"Repayment too high";
            body=de?@"Geben Sie einen kleineren Betrag ein.":@"Enter a smaller amount.";
        }else if(!strcmp(s->text,str(localized(g,0x1839a)))||!strcmp(s->text,str(localized(g,0x1850e)))){
            title=de?@"Betrag muss positiv sein.":@"Enter a positive amount.";
        }else if(!strcmp(s->text,str(localized(g,0x1ef1a)))){
            title=de?@"Die Schlepper streiken":@"Tug crews are on strike";
            body=de?@"Bitte steuern Sie das Schiff selbst.":@"Please steer the ship yourself.";
        }else if(!strcmp(s->text,str(localized(g,0x1ed3c)))){
            title=de?@"Manöverzeit abgelaufen":@"No time left to manoeuvre";
            body=de?@"Ein anderes Schiff kommt zu Hilfe.":@"Another ship is assisting you.";
            hint=de?@"Kosten: 100.000 $":@"Costs: $100000";
        }else if(!strcmp(s->text,str(localized(g,0x1f33e)))){
            title=de?@"Möglicher Seenotfall":@"Possible distress at sea";
        }
        if(title){
            noticeLines(ctx,p,sx(ok+6),title,body,hint);
            return owner;
        }
        if(p.pen==3&&p.h==86&&!strcmp(s->text,str(localized(g,0x17aa4)))){
            rowText(ctx,de?@"Schiff gekauft":@"Ship purchased",CGRectMake(x,y+6,w,15),10.5,0xffffff,YES,NO);
            stroke(ctx,0x93caff,0.38);
            lineSegment(ctx,x,y+26,x+w,y+26);
            rowText(ctx,de?@"Hoffentlich hält der Eimer":@"Let’s hope that old tub",
                    CGRectMake(x,y+31,w,15),9.5,0xffffff,NO,NO);
            rowText(ctx,de?@"noch eine Weile durch.":@"lasts you a while.",
                    CGRectMake(x,y+46,w,15),9.5,0xffffff,NO,NO);
            return owner;
        }
        if(p.h==86&&!strcmp(s->text,str(localized(g,0x176d6)))){
            rowText(ctx,de?@"Sie sollten bald tätig werden.":@"Come on, get into business.",
                    CGRectMake(x,y+7,w,15),10,gold,YES,NO);
            stroke(ctx,0xa88a56,0.32);
            lineSegment(ctx,x,y+27,x+w,y+27);
            rowText(ctx,de?@"Ein Reeder ohne Schiff":@"A shipowner without a ship",
                    CGRectMake(x,y+32,w,15),9.6,paper,NO,NO);
            rowText(ctx,de?@"ist eine traurige Figur.":@"is an odd fish.",
                    CGRectMake(x,y+46,w,15),9.6,paper,NO,NO);
            return owner;
        }
        if(p.h==116&&!strcmp(s->text,str(localized(g,0x1813c)))){
            rowText(ctx,de?@"Registerwechsel":@"Change of register",CGRectMake(x,y+6,w,15),10.4,paper,YES,NO);
            stroke(ctx,0xf2c9a8,0.32);
            lineSegment(ctx,x,y+26,x+w,y+26);
            rowText(ctx,de?@"Pro Schiff kostet der Wechsel 1 Mio. $":@"Changing the register costs $1,000,000",
                    CGRectMake(x,y+31,w,15),9.5,paper,NO,NO);
            rowText(ctx,de?@"zuzüglich der Umzugskosten.":@"per ship plus moving expenses.",
                    CGRectMake(x,y+46,w,15),9.5,paper,NO,NO);
            rowText(ctx,de?@"Möchten Sie einen neuen Heimathafen wählen?":@"Would you like to choose a new home port?",
                    CGRectMake(x,y+69,w,15),9.5,paper,YES,NO);
            return owner;
        }
        if(p.h!=176||strcmp(s->text,str(localized(g,0x17b32))))continue;
        rowText(ctx,de?@"Lieber Kunde,":@"Dear Customer,",CGRectMake(x,y+7,w,15),11,gold,YES,NO);
        rowText(ctx,de?@"unser Büro ist heute geschlossen.":@"Our office is closed for the day.",
                CGRectMake(x,y+24,w,15),9.3,paper,NO,NO);
        stroke(ctx,0xa88a56,0.32);
        lineSegment(ctx,x,y+46,x+w,y+46);
        lineSegment(ctx,x,y+120,x+w,y+120);
        lineSegment(ctx,x+48,y+51,x+48,y+115);
        NSArray *floors=de?@[@"5. Stock",@"4. Stock",@"3. Stock",@"2. Stock"]:@[@"5th floor",@"4th floor",@"3rd floor",@"2nd floor"];
        NSArray *offers=de?@[@"Neue Schiffe",@"Gebrauchte Schiffe in gutem Zustand",@"Günstige gebrauchte Schiffe",@"Inzahlungnahme Ihres alten Schiffs"]:
                           @[@"New ships",@"Used ships in good condition",@"Low-cost used ships",@"Trade in your old ship"];
        for(int j=0;j<4;j++){
            CGFloat top=y+50+j*16.5;
            rowText(ctx,floors[j],CGRectMake(x,top,43,16.5),9,gold,YES,NO);
            rowText(ctx,offers[j],CGRectMake(x+57,top,w-57,16.5),9,paper,NO,NO);
        }
        rowText(ctx,de?@"Wir freuen uns auf Ihren Besuch.":@"We look forward to seeing you soon.",
                CGRectMake(x,y+126,w,15),9.3,paper,NO,NO);
        rowText(ctx,de?@"Ihr Schiffsmakler":@"Shipbrokers Consultants, Inc.",
                CGRectMake(x+64,sx(ok+6),w-64,W(ok+10)),8.7,gold,YES,YES);
        return owner;
    }
    return 0;
}

// The office uses several different palettes on the same blank bitmap.
// Match the palette together with the canvas, never just a shared pen.
typedef enum { OfficeNone,OfficeAccounts,OfficePositions,OfficeRanking,OfficeTrend } OfficePage;
static OfficePage officePage(Game *g,Canvas *layer){
    int picture=layer->cells[20*WIDTH+10].picture;
    if(picture==8)return OfficeTrend;
    if(picture)return OfficeNone;
    const uint16_t *c=g->colors;
    if(c[0]==0x452&&c[2]==0x9a9&&c[3]==0x955)return OfficeAccounts;
    if(c[0]==0xcba&&c[2]==0&&c[3]==0x432)return OfficePositions;
    if(c[0]==0xa87&&c[2]==0x421&&c[3]==0xf00)return OfficeRanking;
    return OfficeNone;
}

static unsigned paletteRGB(unsigned pen){
    return ((pen>>8&15)<<16|(pen>>4&15)<<8|(pen&15))*17;
}

static void tintedPanel(CGContextRef ctx,CGRect box,unsigned pen){
    unsigned rgb=paletteRGB(pen);
    CGFloat r=MIN(3.2,box.size.height*0.14);
    box=CGRectInset(box,0.35,0.35);
    CGContextSaveGState(ctx);
    castShadow(ctx,0.92,1.3,1.4,0.48);
    rounded(ctx,box,r,rgb,0x231e14);
    CGContextRestoreGState(ctx);
    rounded(ctx,CGRectInset(box,0.32,0.32),r,rgb,0xffefd1);
    // Keep the original mid-tone, with light falling from above.
    unsigned high=rgb,low=rgb;
    if(pen==0x059){high=0x106dae;low=0x00437f;}
    if(pen==0xba9){high=0xc6b5a4;low=0xb19e8d;}
    if(pen==0x07f){high=0x1479de;low=0x03408b;}
    if(pen==0x9a9){high=0xb6c4b4;low=0x94a692;}
    if(pen==0x955){high=0xa85e5e;low=0x814343;}
    if(pen==0xf00){high=0xf62018;low=0xae0706;}
    if(pen==0xb00){high=0xd92018;low=0x940706;}
    if(pen==0x421){high=0x603824;low=0x3c1e10;}
    enamel(ctx,CGRectInset(box,0.56,0.56),r-0.4,high,low);
}

static void ledgerRules(CGContextRef ctx,Panel p){
    stroke(ctx,0x637960,0.36);
    if(p.y==48&&p.w==315){
        lineSegment(ctx,14,129,305,129);
    }else if(p.y==35&&p.w==299){
        lineSegment(ctx,25,71,294,71);
    }else if(p.y==59&&p.w==317){
        lineSegment(ctx,12,120,309,120);
        lineSegment(ctx,12,150,309,150);
        lineSegment(ctx,161,67,161,177);
    }
}

// The game appends three zeroes to amounts in thousands. Group the
// resulting whole dollars for display only, including negative balances.
static NSString *ledgerAmount(NSString *v,BOOL german){
    if(![v hasPrefix:@"$ "])return v;
    NSString *number=[[v substringFromIndex:2] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    BOOL negative=[number hasPrefix:@"-"];
    if(negative)number=[number substringFromIndex:1];
    if(!number.length||[number rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound)return v;
    while(number.length>1&&[number hasPrefix:@"0"])number=[number substringFromIndex:1];
    NSMutableString *digits=[number mutableCopy];
    for(NSInteger j=(NSInteger)digits.length-3;j>0;j-=3)[digits insertString:german?@".":@"," atIndex:j];
    return [NSString stringWithFormat:@"%@$\u00a0%@",negative?@"−":@"",digits];
}

static BOOL ledgerText(CGContextRef ctx,Panel p,Label *s,NSString *v,BOOL german){
    const unsigned charcoal=0x12251c;
    if(p.y==48&&p.w==315&&s->y>=51&&s->y<=111&&(s->x==5||s->x==201)){
        int row=(s->y-51)/15;
        BOOL money=s->x==201;
        CGRect box=CGRectMake(money?201:14,52+row*19+(row==4?2:0),money?104:183,18);
        rowText(ctx,money?ledgerAmount(v,german):v,box,9.7,charcoal,row==4,money);
        return YES;
    }
    if(p.y==35&&p.w==299&&(s->x==31||s->x==151)){
        BOOL money=s->x==151;
        CGRect box=CGRectMake(money?151:26,44+(s->y-41)*1.5,money?142:120,22);
        rowText(ctx,money?ledgerAmount(v,german):v,box,10.3,charcoal,s->y==41,money);
        return YES;
    }
    if(p.y==59&&p.w==317){
        BOOL right=s->x==81||s->x==249;
        CGFloat x=s->x==6?11:s->x==81?82:s->x==171?171:244;
        CGFloat width=s->x==6?70:s->x==81?71:s->x==171?70:65;
        rowText(ctx,v,CGRectMake(x,s->y,width,13),9.2,charcoal,s->x==6,right);
        return YES;
    }
    return NO;
}

static const CGRect speedPanel={{240,100},{79,96}};

static CGRect controlBounds(Machine *m,uint32_t p){
    int x=sx(p+4),y=sx(p+6),w=W(p+8),h=W(p+10);
    if(x<0||y<0||x+w>WIDTH||y+h>HEIGHT||w<2||h<2)return CGRectZero;
    return CGRectMake(x,y,w,h);
}

enum { FloorCount=6, FloorPitch=25, FloorSide=16, FloorPadding=5, HeaderHeight=15 };
static CGRect floorPanel(void){
    CGFloat h=2*FloorPadding+(FloorCount-1)*FloorPitch+FloorSide;
    return CGRectMake(30,HeaderHeight+(HEIGHT-HeaderHeight-h)/2,251,h);
}
static CGRect floorButton(int row){
    return CGRectMake(56-FloorSide/2,CGRectGetMinY(floorPanel())+FloorPadding+row*FloorPitch,FloorSide,FloorSide);
}
static CGRect brokerControl(BrokerLayout layout,CGRect box){
    if(layout==BrokerFloors&&box.origin.x==51)
        return floorButton(((int)box.origin.y-56)/FloorPitch);
    return box;
}

// "round" was only five letters. Give both storm choices equal space
// for translated labels, keeping the outside edges and hit areas aligned.
static CGRect stormChoice(Machine *m,const Canvas *screen,uint32_t p,CGRect box){
    if(screen&&screen->cells[0].picture==21&&W(p+38)==300){
        uint32_t first=L(WINDOW+62);
        if(first&&W(first+38)==301&&L(first)==p){
            CGRect left=controlBounds(m,first);
            CGFloat width=MIN(left.size.width,CGRectGetMaxX(box)-CGRectGetMaxX(left)-6);
            if(width>box.size.width){
                box.origin.x=CGRectGetMaxX(box)-width;
                box.size.width=width;
            }
        }
    }
    return box;
}

static BOOL isFuelButton(CGRect box){
    int row=(int)box.origin.y-55;
    return box.origin.x==52&&box.size.width==28&&box.size.height==7&&row>=0&&row<=84&&row%28==0;
}
static CGRect fuelButton(CGRect box){
    return CGRectInset(box,-1.45,-1.4);
}

// The supplied console has a narrow outer margin. Use the same artwork
// coordinates for pointer hits, the moving hand and all digital readouts.
static const CGRect consoleCrop={{28,21},{4186,694}};
static const int keyCenters[]={1751,1970,2186,2402,2620,2839,3059};
static const CGFloat consoleTop=147;
static CGAffineTransform consoleTransform(void){
    CGFloat sx=WIDTH/consoleCrop.size.width,sy=(HEIGHT-consoleTop)/consoleCrop.size.height;
    return CGAffineTransformMake(sx,0,0,sy,-consoleCrop.origin.x*sx,consoleTop-consoleCrop.origin.y*sy);
}

void hdMapControlPointer(Game *g,int *x,int *y){
    Machine *m=&g->cpu;
    CGPoint point=CGPointMake(*x+0.5,*y+0.5);
    Canvas *screen=canvas(g,L(SCREEN+0x244));
    if(screen&&screen->cells[0].picture==21){
        uint32_t first=L(WINDOW+62),right=first?L(first):0;
        if(right){
            CGRect raw=controlBounds(m,right);
            if(CGRectContainsPoint(stormChoice(m,screen,right,raw),point))*x=CGRectGetMidX(raw);
        }
        return;
    }
    if(screen&&screen->cells[10*WIDTH+10].picture==1){
        // A modal dialog can cover the switch (e.g. the About dialog).
        if(L(WINDOW+62))return;
        if(point.y>=consoleTop){
            CGPoint local=CGPointApplyAffineTransform(point,CGAffineTransformInvert(consoleTransform()));
            if(CGRectContainsPoint(CGRectMake(91,140,864,468),local)){
                *x=30;*y=180;
                return;
            }
            // The seven lamps are weekdays. Only the switch is clickable.
            if(*x<78&&*y>=160)*x=110;
        }
        if(*x>=246&&*x<255&&*y>=15&&*y<=143)*x=258;
        return;
    }
    if(brokerLayout(m)!=BrokerFloors){
        if(*x<50||*x>81)return;
        int n=0;
        for(uint32_t p=L(WINDOW+62);p&&n++<96;p=L(p)){
            CGRect raw=controlBounds(m,p);
            if(isFuelButton(raw)&&CGRectContainsPoint(fuelButton(raw),point)){
                *x=CGRectGetMidX(raw);
                *y=CGRectGetMidY(raw);
                break;
            }
        }
        return;
    }
    BOOL oldHit=NO;
    int count=0;
    for(uint32_t p=L(WINDOW+62);p&&count++<FloorCount;p=L(p)){
        CGRect original=controlBounds(m,p);
        CGRect key=brokerControl(BrokerFloors,original);
        CGRect caption=CGRectMake(80,key.origin.y,196,key.size.height);
        if(CGRectContainsPoint(key,point)||CGRectContainsPoint(caption,point)){
            *x=CGRectGetMidX(original);
            *y=CGRectGetMidY(original);
            return;
        }
        oldHit|=CGRectContainsPoint(original,point);
    }
    // A click in a gap must not activate a displaced Classic button.
    if(oldHit)*x=50;
}

// A later dialog erases only the part of a Classic label that it covers.
// Rebuilding the whole line in Noto Sans would put it above the frame.
// Use the actual surviving pixels, since panel IDs can be reused.
static BOOL coveredByDialog(Canvas *layer,const PanelStyle *styles,int id,const Label *s){
    int right=MIN(WIDTH,s->x+s->w),bottom=MIN(HEIGHT,s->y+s->h);
    int owner=-1,cover=0;
    for(int y=s->y;y<bottom;y++)for(int x=s->x;x<right;x++){
        Cell cell=layer->cells[y*WIDTH+x];
        if(cell.label==id)owner=cell.panel;
        else if(styles[cell.panel]==PanelDialog)cover=cell.panel;
        if(owner>=0&&cover&&cover!=owner)return YES;
    }
    return NO;
}

// The captain's cabin uses the original 320 x 200 positions for the
// live orders, the note, the chalk writing and the changing harbour view.
static void steelRivet(CGContextRef ctx,CGFloat x,CGFloat y,CGFloat r){
    CGRect box=CGRectMake(x-r,y-r,2*r,2*r);
    fill(ctx,0x443832);
    CGContextFillEllipseInRect(ctx,CGRectOffset(CGRectInset(box,-0.16,-0.16),0.18,0.36));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx,box);CGContextClip(ctx);
    sheen(ctx,box,NO,(unsigned[]){0xffedcc,0xc0ad8e,0x746550,0x3e322a},4);
    fill(ctx,0xfffaeb);
    CGContextFillEllipseInRect(ctx,CGRectMake(x-r*0.68,y-r*0.78,r*0.76,r*0.53));
    CGContextRestoreGState(ctx);
}

// The office field shares the baseline and height of the three buttons.
static CGRect officeStatusRect(Panel p){
    return CGRectMake(p.x,p.y+1,p.w-1,p.h-2);
}

// Classic uses orange (#f50) for prompts such as choosing a home port.
// The bottom row shares one pixel with the frame above it.
static CGRect noticeRect(Panel p){
    CGFloat inset=p.y+p.h==HEIGHT?1.2:0;
    return CGRectMake(p.x,p.y+inset,p.w,p.h-inset);
}

static void floorPlate(CGContextRef ctx,CGRect box){
    CGContextSaveGState(ctx);
    castShadow(ctx,1.5,2.1,2.2,0.6);
    rounded(ctx,box,5.4,0x353544,0x181831);
    CGContextRestoreGState(ctx);
    enamel(ctx,CGRectInset(box,0.45,0.45),5.05,0xf5f5f8,0x686875);
    enamel(ctx,CGRectInset(box,1.3,1.3),4.4,0xcdcdd1,0xaaaab0);
    for(int i=0;i<4;i++){
        CGFloat x=(i&1)?CGRectGetMaxX(box)-3.6:box.origin.x+3.6;
        CGFloat y=(i&2)?CGRectGetMaxY(box)-3.6:box.origin.y+3.6;
        steelRivet(ctx,x,y,0.95);
    }
}

// Both the cobalt keys and ochre nameplates have the original
// lower-right shadow. Keep the two faces on the same baseline.
static void floorFace(CGContextRef ctx,CGRect box,BOOL key,BOOL pressed){
    CGFloat r=key?2.45:1.55;
    CGRect outer=CGRectInset(box,0.22,0.22);
    CGContextSaveGState(ctx);
    castShadow(ctx,pressed?0.35:2.05,pressed?0.5:2.3,pressed?0.4:0.95,0.65);
    rounded(ctx,outer,r,key?0x080a61:0x734308,key?0x06074c:0x774908);
    CGContextRestoreGState(ctx);
    enamel(ctx,CGRectInset(box,0.45,0.45),r-0.18,key?0x878cff:0xffdc83,key?0x06066a:0x995905);
    unsigned top=key?(pressed?0x01036d:0x272def):0xe19a0b;
    unsigned bottom=key?(pressed?0x191bb4:0x0103b0):0xb97600;
    enamel(ctx,CGRectInset(box,0.95,0.95),r-0.6,top,bottom);
}

static void wallPlates(CGContextRef ctx){
    // Recessed perforations with a light lip along the lower edge.
    enamel(ctx,CGRectMake(0,0,140,200),0,0xd4d3c4,0xb7b6a8);
    for(int y=4;y<200;y+=4)for(int x=0;x<138;x+=5){
        if(x>6&&x<132&&y>5&&y<91)continue;
        if(x>34&&x<116&&y>104&&y<195)continue;
        fill(ctx,0xf4f2dc);CGContextFillEllipseInRect(ctx,CGRectMake(x-1,y-0.8,2,2));
        fill(ctx,0x79796e);CGContextFillEllipseInRect(ctx,CGRectMake(x-1,y-1.08,2,2));
        fill(ctx,0x2c2d2b);CGContextFillEllipseInRect(ctx,CGRectMake(x-0.83,y-0.96,1.66,1.6));
    }
    sheen(ctx,CGRectMake(138,0,182,200),YES,(unsigned[]){0x453e36,0xb39c82,0x9d8c76,0xbba385,0x847465},5);
    for(int j=0;j<2;j++){
        CGFloat x=j?308:139;
        stroke(ctx,0x372b23,0.95);lineSegment(ctx,x,0,x,200);
        stroke(ctx,0xe2cbae,0.6);lineSegment(ctx,x+0.87,0,x+0.87,200);
    }
    for(int i=0;i<15;i++){
        steelRivet(ctx,142.6,4.4+i*14,1.46);
        steelRivet(ctx,303,4.4+i*14,1.46);
        steelRivet(ctx,314,12.5+i*14,1.46);
    }
    CGRect note=CGRectMake(5.5,5,128,87);
    CGContextSaveGState(ctx);
    castShadow(ctx,1.15,1.45,0.9,0.70);
    fill(ctx,0xfffdf7);CGContextFillRect(ctx,note);
    CGContextRestoreGState(ctx);
    enamel(ctx,note,0,0xffffff,0xf9f8f2);
    for(int i=0;i<4;i++)steelRivet(ctx,i&1?131:8,i&2?89.5:7.7,0.95);
}

static void cutCorners(CGContextRef ctx,CGRect box,CGFloat cut){
    CGFloat left=box.origin.x,right=CGRectGetMaxX(box),top=box.origin.y,bottom=CGRectGetMaxY(box);
    CGPoint corners[]={{left+cut,top},{right-cut,top},{right,top+cut},{right,bottom-cut},
                       {right-cut,bottom},{left+cut,bottom},{left,bottom-cut},{left,top+cut}};
    CGContextAddLines(ctx,corners,8);
    CGContextClosePath(ctx);
}

static void metalRim(CGContextRef ctx,CGRect box,CGFloat cut,unsigned edge,unsigned top,unsigned bottom){
    CGContextSaveGState(ctx);
    cutCorners(ctx,box,cut);CGContextClip(ctx);
    sheen(ctx,box,NO,(unsigned[]){top,bottom},2);
    CGContextRestoreGState(ctx);
    cutCorners(ctx,box,cut);stroke(ctx,edge,0.48);CGContextStrokePath(ctx);
}

static void porthole(CGContextRef ctx,CGImageRef image){
    CGRect base=CGRectMake(150,-6,148,110);
    CGContextSaveGState(ctx);
    castShadow(ctx,1.7,2.1,1.8,0.83);
    cutCorners(ctx,base,15);
    fill(ctx,0x302618);CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
    metalRim(ctx,base,15,0x312c29,0xf9eacf,0x47372c);
    metalRim(ctx,CGRectInset(base,1.16,1.16),14.3,0x94816a,0xc1b099,0x9b876e);
    CGRect seal=CGRectMake(164,5.5,119,90);
    metalRim(ctx,seal,10,0x635749,0x282625,0xebd2a7);
    metalRim(ctx,CGRectInset(seal,1.25,1.25),9.2,0x31251d,0x1d1b19,0x1d1c1a);
    metalRim(ctx,CGRectInset(seal,2.2,2.2),8.6,0xe4caa2,0xfff4da,0x4f4539);
    metalRim(ctx,CGRectInset(seal,3.05,3.05),8.2,0x7e6a51,0xc5b49b,0x97856d);
    metalRim(ctx,CGRectMake(177.25,16.3,95.5,69.5),4.4,0x766550,0x25221f,0xf6e6c6);
    metalRim(ctx,CGRectMake(178.25,17.3,93.5,67.5),3.7,0x483a2d,0x151515,0x2b3333);
    if(image){
        CGContextSaveGState(ctx);
        cutCorners(ctx,CGRectMake(179,18,92,66),3.2);CGContextClip(ctx);
        CGContextTranslateCTM(ctx,179,84);
        CGContextScaleCTM(ctx,1,-1);
        CGContextDrawImage(ctx,CGRectMake(0,0,92,66),image);
        CGContextRestoreGState(ctx);
    }
    // Fasteners, two knuckle hinges and the sliding dog on the left.
    for(int i=0;i<4;i++){
        CGFloat x=(CGFloat[]){185,197,253,265}[i];
        steelRivet(ctx,x,2.3,1.38);steelRivet(ctx,x,100.1,1.38);
        steelRivet(ctx,157,(CGFloat[]){24,35,68,79}[i],1.38);
    }
    for(int i=0;i<2;i++){
        CGFloat y=21+i*44;
        rounded(ctx,CGRectMake(282,y,13,17),0.6,0x594637,0x3f3226);
        enamel(ctx,CGRectMake(282.3,y+0.3,12.4,16.1),0.45,0xd1bda0,0x93806a);
        for(int j=0;j<5;j++){
            CGRect knuckle=CGRectMake(281,y+3.26*j,5.1,3.1);
            sheen(ctx,knuckle,YES,(unsigned[]){0x332c23,0x948371,0xfceaca,0x988875,0x4b4031},5);
        }
        steelRivet(ctx,291,y+3.5,1.24);steelRivet(ctx,291,y+13.2,1.24);
    }
    CGContextSaveGState(ctx);
    castShadow(ctx,0.9,1.1,0.95,0.75);
    rounded(ctx,CGRectMake(152,46,22,12),2.3,0x63533f,0x423626);
    CGContextRestoreGState(ctx);
    enamel(ctx,CGRectMake(152.4,46.25,21.1,11.1),2,0xd2c3a9,0x897763);
    steelRivet(ctx,157.5,51.8,5.6);
    rounded(ctx,CGRectMake(141.4,49.05,30.5,5.2),0.9,0x392c1b,0x30291f);
    sheen(ctx,CGRectMake(141.85,49.26,29.8,4.62),NO,(unsigned[]){0xe0d7b8,0xfffbe4,0xb2a58d,0x524535,0x806c54},5);
}

static void woodGrain(CGContextRef ctx,CGRect box,BOOL vertical){
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,box);
    CGContextTranslateCTM(ctx,box.origin.x,box.origin.y);
    CGFloat length=vertical?box.size.height:box.size.width;
    CGFloat width=vertical?box.size.width:box.size.height;
    if(vertical)CGContextConcatCTM(ctx,CGAffineTransformMake(0,1,1,0,0,0));
    for(int j=0;j<width*4;j++){
        CGFloat t=j*0.25,dx=length*0.14;
        if(j%3)CGContextSetRGBStrokeColor(ctx,0.22,0.072,0.01,0.19);
        else CGContextSetRGBStrokeColor(ctx,1,0.7,0.35,0.21);
        CGContextSetLineWidth(ctx,0.09+0.07*cos(j*2.7));
        CGContextMoveToPoint(ctx,0,t);
        for(int i=1;i<=7;i++){
            CGFloat a=t+0.34*sin(j*9.17+i*3.1),b=t+0.29*cos(j*3.14+i*1.9);
            CGContextAddCurveToPoint(ctx,dx*(i-0.7),a,dx*(i-0.4),b,dx*i+length*0.02,a);
        }
        CGContextStrokePath(ctx);
    }
    CGContextRestoreGState(ctx);
}

static void chalkboard(CGContextRef ctx){
    CGRect box=CGRectMake(144,110,178,98);
    rounded(ctx,box,0.6,0x431d0e,0x341e10);
    const unsigned walnut[]={0xf4c593,0xae6741,0x6a371c,0x9b6036,0x482310};
    CGRect rail=CGRectMake(144,110,178,7.5);
    sheen(ctx,rail,NO,walnut,5);
    woodGrain(ctx,rail,NO);
    for(int i=0;i<2;i++){
        CGRect side=CGRectMake(i?314:144,110,8,90);
        CGContextSaveGState(ctx);
        CGContextMoveToPoint(ctx,i?322:144,110);
        CGContextAddLineToPoint(ctx,i?314:152,117.5);
        CGContextAddLineToPoint(ctx,i?314:152,200);
        CGContextAddLineToPoint(ctx,i?322:144,200);
        CGContextClosePath(ctx);CGContextClip(ctx);
        sheen(ctx,side,YES,walnut,5);
        woodGrain(ctx,side,YES);
        CGContextRestoreGState(ctx);
        bolt(ctx,i?309:156,113.1,0.76);
    }
    CGRect slate=CGRectMake(152,117.5,162,85);
    enamel(ctx,slate,0,0x343b3c,0x252b2c);
    // Faint wiped chalk grain, stationary while the cargo list changes.
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,slate);
    for(int j=0;j<230;j++){
        CGFloat y=118+((j*193)%815)*0.1,x=126+(j*47)%165;
        CGContextSetRGBStrokeColor(ctx,0.88,0.9,0.84,0.014);
        CGContextSetLineWidth(ctx,0.3+(j%8)*0.17);
        lineSegment(ctx,x,y,x+44,y+sin(j)*4);
    }
    CGContextRestoreGState(ctx);
    stroke(ctx,0x151310,0.82);lineSegment(ctx,152,117.5,314,117.5);
    lineSegment(ctx,152,117.5,152,200);
    stroke(ctx,0xad8a5b,0.44);lineSegment(ctx,314,117.5,314,200);
}

static void clipboard(CGContextRef ctx,Game *g){
    CGRect board=CGRectMake(32,102,86,95);
    CGContextSaveGState(ctx);
    castShadow(ctx,1.8,2,1.8,0.72);
    rounded(ctx,board,3.8,0x562b16,0x2d1b14);
    CGContextRestoreGState(ctx);
    enamel(ctx,CGRectInset(board,0.23,0.23),3.7,0xe7ae79,0x67351f);
    enamel(ctx,CGRectInset(board,0.97,0.97),3,0xb6734a,0x91512d);
    woodGrain(ctx,CGRectInset(board,1.4,1.4),YES);
    CGRect paper=CGRectMake(39,107,73,84);
    CGContextSaveGState(ctx);
    castShadow(ctx,0.85,1.1,0.7,0.78);
    fill(ctx,0xf5ebd7);CGContextFillRect(ctx,CGRectOffset(paper,0.42,0.57));
    CGContextRestoreGState(ctx);
    enamel(ctx,paper,0,0xffffff,0xfcf9f2);
    // Hanging hook and the spring-steel paper clip.
    stroke(ctx,0x453924,1);lineSegment(ctx,75,93,75,99);
    steelRivet(ctx,75,101.4,4.2);
    rounded(ctx,CGRectMake(54,105,42,5),1.25,0x615746,0x57432e);
    enamel(ctx,CGRectMake(54.26,105.15,41.4,4.6),1,0xfffaeb,0x827667);
    sheen(ctx,CGRectMake(58,103,34,5.25),NO,(unsigned[]){0x867966,0xfff8ea,0xb8ac96,0x746753,0xcfc3ab},5);
    bolt(ctx,75,101.5,1.6);
    words(ctx,g->german?@"BEFEHLE":@"ORDERS",CGRectMake(40,110,71,21.5),8.7,0x191c1e,YES);
    NSArray *orders=g->german?@[@"REPARATUR",@"TANKEN",@"CHARTER",@"AUFLEGEN",@"LADEN"]:@[@"REPAIR",@"REFUEL",@"CHARTER",@"LAY UP",@"LOAD"];
    Machine *m=&g->cpu;
    int pressed=g->pressed&&sx(g->pressed+4)==41?sx(g->pressed+6):-1;
    CGContextSaveGState(ctx);
    CGContextSetLineDash(ctx,0,(CGFloat[]){2.8,1.15},2);
    for(int i=0;i<5;i++){
        CGFloat y=132+12*i;
        stroke(ctx,0x35312c,0.42);
        lineSegment(ctx,40,y,111,y);
        CGRect row=CGRectMake(40,y+0.4,71,11.3);
        if(pressed>=y&&pressed<y+12){
            fill(ctx,0xf5d697);CGContextFillRect(ctx,row);
        }
        words(ctx,orders[i],row,7.35,0x171b1e,YES);
    }
    CGContextRestoreGState(ctx);
}

#include "SeaHazards.h"

// The dock painting is 1586 x 992. Fade the waves out at the hull,
// stone quay, bollards and chains before compositing the moving cargo.
static float dockWaterWeight(float x,float y){
    float edge=fminf(y-704,921-y);
    float side=fminf(x,1586-x);
    if(side<340&&y>764){
        float post=fminf(fabsf(side-58)-32,fabsf(side-279)-35);
        edge=fminf(edge,fmaxf(post,780-y));
        if(side<280){
            float arc=(side-169)/90;
            float chain=side<58?852-0.8f*side:864-25*arc*arc;
            edge=fminf(edge,fabsf(y-chain)-19);
        }
    }
    float a=fminf(1,fmaxf(0,edge/14));
    return a*a*(3-2*a);
}

typedef struct {float dx,dy,light;} Ripple;
// Two crossing wave trains and a shorter wind ripple. Compress the
// spacing towards the waterline and light the sun-facing slopes.
static Ripple dockRipple(float x,float depth,float seconds,float weight){
    float a=0.024f*x+0.185f*depth-2.45f*seconds;
    float b=0.046f*x-0.337f*depth+3.46f*seconds;
    float c=0.083f*x+0.678f*depth-5.22f*seconds+0.47f*sinf(a);
    float slope=0.53f*cosf(a)+0.29f*cosf(b)+0.18f*cosf(c);
    float crest=fmaxf(0,(slope-0.46f)*1.85f);
    return (Ripple){
        weight*(1.9f*sinf(a)+0.92f*sinf(b)+0.42f*sinf(c))*HDWidth/1586,
        weight*(0.62f*sinf(a)-0.37f*sinf(b)+0.26f*sinf(c))*HDHeight/992,
        weight*(10*slope+36*crest*crest)
    };
}
static inline uint32_t dockLerp(uint32_t a,uint32_t b,unsigned f){
    const unsigned rb=0xff00ff,green=0xff00;
    unsigned r=(((a&rb)*(256-f)+(b&rb)*f+0x800080)>>8)&rb;
    unsigned g=(((a&green)*(256-f)+(b&green)*f+0x8000)>>8)&green;
    return 0xff000000|r|g;
}
// Event pictures also cycle water colours in Classic. Mask off the raft,
// the distant breakwater, and the foreground posts/chains in the HD views.
// Coordinates are in the 320 x 200 game frame.
static float eventWaterWeight(int picture,float x,float y){
    float edge=fminf(x,WIDTH-x);
    if(picture==10){
        float raft=fmaxf(x-100,fmaxf(91-y,y-114));
        edge=fminf(edge,raft);
    }else if(picture==16){
        if(x<138)edge=fminf(edge,y-89);
        if(y>110){
            float side=fminf(x,WIDTH-x);
            float post=fminf(fabsf(side-35),fabsf(side-113));
            edge=fminf(edge,post-10);
            float sag=0.024f*(post-39)*(post-39);
            edge=fminf(edge,fabsf(y-(135-sag*0.32f))-4.6f);
        }
    }
    return seaRamp(edge/4);
}

static Ripple eventSwell(float u,float v,float time,int picture,float weight){
    // Crossing swells, with shorter ripples travelling down the wind.
    // The projected crests compress as they approach the horizon.
    float depth=46*log1pf(v/14);
    float a=0.117f*u+0.33f*depth-2.65f*time;
    float b=0.164f*u-0.58f*depth+3.45f*time;
    float c=0.46f*u+1.6f*depth-5.8f*time+0.7f*sinf(b);
    float slope=0.54f*cosf(a)+0.29f*cosf(b)+0.17f*cosf(c);
    float foam=fmaxf(0,(slope-0.54f)*2.1f);
    float amp=weight*(picture==20?1.42f:0.66f);
    float heave=amp*HDScale*(0.14f+v*0.008f);
    return (Ripple){heave*(0.63f*sinf(b)+0.18f*sinf(c)),
                    heave*(0.89f*sinf(a)-0.44f*sinf(b)+0.10f*sinf(c)),
                    amp*(14*slope+43*foam*foam)};
}

// Classic cycles the storm's foreground pen together with the waves.
// Lift its six colours into a legible range on the dark HD panel. Reading
// the pen directly keeps the pulse in step even when frames are skipped.
static unsigned stormInk(const Game *g){
    unsigned pen=g->colors[1];
    unsigned r=MIN(255,144+15*((pen>>8)&15));
    unsigned green=MIN(255,132+13*((pen>>4)&15));
    unsigned b=MIN(255,126+13*(pen&15));
    return (r<<16)|(green<<8)|b;
}

static void stormRim(CGContextRef ctx,CGRect box,const Game *g){
    CGFloat light=MIN(1,MAX(0,((int)(g->colors[1]>>8)-4)/3.0));
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx,0.12+0.78*light);
    CGPathRef path=CGPathCreateWithRoundedRect(CGRectInset(box,0.88,0.88),5,5,NULL);
    stroke(ctx,0xffedb5,0.95);
    CGContextAddPath(ctx,path);
    CGContextStrokePath(ctx);
    CGPathRelease(path);
    CGContextRestoreGState(ctx);
}

static void stormRain(CGContextRef ctx,unsigned tick){
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,CGRectMake(0,15,WIDTH,HEIGHT-15));
    for(int layer=0;layer<2;layer++){
        float length=layer?3.5f:1.75f;
        CGContextSetLineWidth(ctx,layer?0.21:0.14);
        CGContextSetRGBStrokeColor(ctx,0.82,0.92,1,layer?0.24:0.17);
        for(int i=0;i<320;i++){
            float drift=tick*(1.9f+0.8f*layer+0.7f*seaHash(i,6));
            float y=fmodf(seaHash(i,layer)*204+drift,204);
            float x=fmodf(seaHash(i,layer+7)*328+0.52f*drift,328)-4;
            CGContextMoveToPoint(ctx,x,y);
            CGContextAddLineToPoint(ctx,x+length*0.52f,y+length);
        }
        CGContextStrokePath(ctx);
    }
    CGContextRestoreGState(ctx);
}

static void drawCastaway(CGContextRef ctx,const Canvas *layer,CGImageRef *poses){
    // The rescue blit at (24,84) selects one of five positions. Its
    // source coordinates, not a second clock, drive the call for help.
    Cell cell=layer->cells[84*WIDTH+24];
    int row=cell.uv/WIDTH;
    int index=(row-16)/20;
    if(cell.picture!=12||row<16||index>=5||!poses[index]||!poses[2])return;

    // Shoulder line and relative scale in the 810 x 486 source frames.
    // The two overhead poses were drawn smaller to get the hands in frame.
    static const struct { CGFloat x,y,scale; } shoulder[]={
        {405,220,1},{405,220,1},{405,220,1},{404,241,1.1236},{406,231,1.032}
    };
    // Keep the head, neck and torso from pose 2 fixed to the raft. The
    // cut follows the collar and shirt, leaving the raised hands free.
    static const CGPoint body[]={
        {405,68},{366,80},{334,116},{334,182},{354,225},{323,265},
        {267,332},{267,486},{543,486},{543,332},{487,265},{456,225},
        {476,182},{476,116},{444,80}
    };
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,CGRectMake(0,0,WIDTH,100.1));
    CGContextTranslateCTM(ctx,19,70.9);
    CGContextScaleCTM(ctx,1./15,1./15);
    for(int part=0;part<2;part++){
        int pose=part?index:2;
        CGContextSaveGState(ctx);
        // Complementary clips share the same pixel boundary at the sleeves.
        CGContextSetShouldAntialias(ctx,false);
        if(part)CGContextAddRect(ctx,CGRectMake(-60,-70,930,570));
        CGContextAddLines(ctx,body,sizeof(body)/sizeof(body[0]));
        CGContextClosePath(ctx);
        CGContextEOClip(ctx);
        CGContextSetShouldAntialias(ctx,true);
        CGContextTranslateCTM(ctx,405,220);
        CGContextScaleCTM(ctx,shoulder[pose].scale,-shoulder[pose].scale);
        CGContextDrawImage(ctx,CGRectMake(-shoulder[pose].x,shoulder[pose].y-486,810,486),poses[pose]);
        CGContextRestoreGState(ctx);
    }
    CGContextRestoreGState(ctx);
}

static void drawWater(uint32_t *target,const uint32_t *dock,unsigned age,int picture){
    int first=HDHeight*704/992,last=HDHeight*921/992;
    if(picture==10){first=80*HDScale;last=HDHeight;}
    if(picture==16){first=77*HDScale;last=159*HDScale;}
    if(picture==20){first=105*HDScale;last=HDHeight;}
    const float seconds=age*0.02f;
    // Interpolate the surface normals along each scanline. Always sample
    // the original reflection, so repeated frames never accumulate blur.
    dispatch_apply(16,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(size_t stripe){
        int end=first+(last-first)*(stripe+1)/16;
        for(int y=first+(last-first)*stripe/16;y<end;y++){
            float v=(y+0.5f)*992/HDHeight;
            float depth=picture==9?210*log1pf((v-704)/172):0;
            float strength=0.63f+(v-704)*0.002f;
            float offshore=(y-first)/(float)HDScale;
            float fade=seaRamp(offshore/3)*seaRamp((last-y)/(float)(HDScale*5));
            Ripple left={0};
            for(int x=0;x<HDWidth;x+=HDScale){
                float u=(x+HDScale)*1586.0f/HDWidth;
                float gx=x/(float)HDScale+1,gy=y/(float)HDScale;
                Ripple right=picture==9?dockRipple(u,depth,seconds,strength*dockWaterWeight(u,v)):
                    eventSwell(gx,offshore,seconds,picture,fade*eventWaterWeight(picture,gx,gy));
                if(!left.dx&&!right.dx&&!left.dy&&!right.dy){left=right;continue;}
                for(int j=0;j<HDScale;j++){
                    if(x+j==HDWidth-1)continue;
                    float f=j/(float)HDScale;
                    float dx=left.dx+f*(right.dx-left.dx);
                    float dy=left.dy+f*(right.dy-left.dy);
                    int ix=(int)floorf(dx),iy=(int)floorf(dy);
                    int sx=MIN(HDWidth-2,MAX(0,x+j+ix));
                    const uint32_t *p=dock+MIN(HDHeight-2,MAX(0,y+iy))*HDWidth+sx;
                    unsigned fx=(unsigned)((dx-ix)*256),fy=(unsigned)((dy-iy)*256);
                    uint32_t top=dockLerp(p[0],p[1],fx);
                    uint32_t bottom=dockLerp(p[HDWidth],p[HDWidth+1],fx);
                    int light=(int)(left.light+f*(right.light-left.light));
                    target[y*HDWidth+x+j]=shade(dockLerp(top,bottom,fy),light);
                }
                left=right;
            }
        }
    });
}

// Picture 37 is the continuous paper. The telex sends a separate label
// for every character, including spaces, at the Classic font advances.
static BOOL isTelex(const Canvas *layer){
    return layer->cells[46*WIDTH+67].picture==37;
}

static void telexSheet(CGContextRef ctx){
    CGRect page=CGRectMake(67,46,192,109);
    CGContextSaveGState(ctx);
    castShadow(ctx,1.5,1.9,2,0.65);
    fill(ctx,0xffffff);
    CGContextFillRect(ctx,page);
    CGContextRestoreGState(ctx);
    CGContextSaveGState(ctx);
    const CGFloat dash[]={1.1,1.2};
    for(int side=0;side<2;side++){
        CGFloat x=side?253:73,edge=side?248:78;
        fill(ctx,0xf5f6f7);
        CGContextFillRect(ctx,CGRectMake(side?edge:67,46,11,109));
        stroke(ctx,0xb7bec3,0.24);
        CGContextSetLineDash(ctx,0,dash,2);
        lineSegment(ctx,edge,46,edge,155);
        CGContextSetLineDash(ctx,0,NULL,0);
        // Opaque recessed holes keep the chart symbols behind the sheet.
        for(int i=0;i<10;i++){
            CGRect hole=CGRectMake(x-1.95,49.5+i*11,3.9,3.9);
            fill(ctx,0xc0c7ca);CGContextFillEllipseInRect(ctx,hole);
            fill(ctx,0x293944);CGContextFillEllipseInRect(ctx,CGRectOffset(hole,0,0.36));
        }
    }
    stroke(ctx,0xd7dce0,0.27);
    lineSegment(ctx,81,62.2,244,62.2);
    CGContextRestoreGState(ctx);
}

static void telexLines(CGContextRef ctx,const Scene *scene,const uint16_t *visible){
    // Leave the actual OK control (y=144) to the normal controls pass.
    const Label *positions[9][WIDTH]={0};
    for(int i=1;i<=scene->labelCount;i++){
        const Label *label=&scene->labels[i-1];
        int row=label->y-54;
        if(!visible[i]||row<0||row>=90||row%10||label->x<81||label->h!=8)continue;
        if(label->x<WIDTH)positions[row/10][label->x]=label;
    }
    for(int i=0;i<9;i++){
        CGRect line=CGRectMake(82,52+i*10.0,162,9);
        // Label slots are recycled during long games. Read left to right.
        NSMutableString *text=[NSMutableString string];
        for(int x=81;x<WIDTH;x++){
            const Label *letter=positions[i][x];
            if(letter)[text appendString:[NSString stringWithCString:letter->text encoding:NSISOLatin1StringEncoding]];
        }
        words(ctx,text,line,i?7.3:7.6,i?0x131e29:0xad2721,NO);
    }
}

// A broadside marker in the proportions of the reference. The route
// runs through its waterline. Mirror the whole vessel on westbound legs.
enum { MaxPassage=40, PortCount=28 };
typedef struct {
    CGPoint path[MaxPassage],ship;
    int count,origin,destination;
    BOOL west;
} Passage;

static void drawFreighter(CGContextRef ctx,CGPoint position,BOOL west){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,position.x,position.y);
    CGContextScaleCTM(ctx,west?-0.089:0.089,0.089);
    CGContextTranslateCTM(ctx,-69,-63);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    castShadow(ctx,0.18,0.48,0.68,0.97);
    CGContextBeginTransparencyLayer(ctx,NULL);
    // Masts, ventilator and crossed derricks between the two houses.
    stroke(ctx,0x243241,5);
    lineSegment(ctx,25,40,25,23);
    lineSegment(ctx,44,32,44,12);
    lineSegment(ctx,107,21,107,3);
    stroke(ctx,0xfffaeb,4.2);
    lineSegment(ctx,26,40,26,24);
    lineSegment(ctx,44,32,44,11);
    lineSegment(ctx,106,21,106,2);
    stroke(ctx,0xf8f2dc,2.9);
    lineSegment(ctx,65,41,65,24);
    lineSegment(ctx,65,24,80,37);
    lineSegment(ctx,79,37,89,25);
    stroke(ctx,0xc0ad8e,1.8);
    lineSegment(ctx,86,40,70,26);
    fill(ctx,0x172331);
    CGContextFillRect(ctx,CGRectMake(35,28,21,18));
    CGContextFillRect(ctx,CGRectMake(94,16,27,30));
    const unsigned ivory[]={0xfffdf1,0xd3c5a9,0xffffff};
    sheen(ctx,CGRectMake(38,27,17,17),YES,ivory,3);
    sheen(ctx,CGRectMake(96,17,22,29),YES,ivory,3);
    stroke(ctx,0xfffbed,3.8);
    lineSegment(ctx,97,18,117,16);
    lineSegment(ctx,12,42,99,42);
    stroke(ctx,0xb6b0a1,2.9);
    lineSegment(ctx,14,45,129,42);
    // Dark bow, thin copper waterline and stepped white upper deck.
    const CGPoint hull[]={{1,47},{54,46},{97,43},{137,40},{128,66},{14,77}};
    CGContextAddLines(ctx,hull,6);CGContextClosePath(ctx);
    fill(ctx,0x09131f);stroke(ctx,0x03101b,2.7);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    stroke(ctx,0xaa4322,3.1);
    lineSegment(ctx,15,76,125,65);
    stroke(ctx,0xe68c47,1.4);
    lineSegment(ctx,15,75,124,64);
    const CGPoint deck[]={{1,47},{80,46},{84,43},{132,42},{137,40},{132,53},{81,57},{5,61}};
    CGContextSaveGState(ctx);
    CGContextAddLines(ctx,deck,8);CGContextClosePath(ctx);CGContextClip(ctx);
    sheen(ctx,CGRectMake(0,40,138,22),NO,(unsigned[]){0xfffcf5,0xfff8e6,0xc2bdb2,0xffffff},4);
    CGContextRestoreGState(ctx);
    stroke(ctx,0x696e72,2.6);
    lineSegment(ctx,88,49,94,49);
    lineSegment(ctx,122,46,127,46);
    stroke(ctx,0xfffdf8,1.6);
    lineSegment(ctx,7,59,80,56);
    CGContextEndTransparencyLayer(ctx);
    CGContextRestoreGState(ctx);
}

static void portPin(CGContextRef ctx,CGPoint point){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,point.x,point.y);
    CGRect pin=CGRectMake(-1.32,-1.32,2.64,2.64);
    castShadow(ctx,0.12,0.26,0.34,0.95);
    fill(ctx,0x412406);
    CGContextFillEllipseInRect(ctx,CGRectInset(pin,-0.16,-0.16));
    CGContextAddEllipseInRect(ctx,pin);
    CGContextClip(ctx);
    sheen(ctx,pin,NO,(unsigned[]){0xfff6a2,0xffdf62,0xc87704,0xffce42,0x7f3702},5);
    fill(ctx,0xffffed);
    CGContextFillEllipseInRect(ctx,CGRectMake(-0.88,-1.09,1.64,1.22));
    CGContextRestoreGState(ctx);
}

static CGPoint atlasPoint(CGPoint p){
    return CGPointMake(mapCoordinates.origin.x+p.x/1729*mapCoordinates.size.width,
                       mapCoordinates.origin.y+p.y/910*mapCoordinates.size.height);
}

// The painted map is not equirectangular. Register narrow channels on the
// artwork so the game's shared waypoints stay in the water at this scale.
static CGPoint waypoint(int lon,int lat){
    // Tenths of a degree in the simulation, pixels in the 1729 x 910
    // illustration. All 55 routes share these coastal fixes.
    static const struct {short lon,lat,x,y;} channels[]={
        {-1700,550,116,201},{-1700,620,32,194},{-1680,680,80,104},{-1650,630,50,126},
        {-1600,140,96,387},{-1600,240,135,307},{-1600,480,157,217},{-1590,220,127,319},
        {-1500,450,173,218},{-1400,220,170,357},{-1400,240,181,294},{-1400,380,193,241},
        {-1400,400,192,236},{-1400,480,190,200},{-1390,190,185,327},{-1300,300,198,289},
        {-1300,400,204,220},{-1250,230,209,308},{-1250,300,219,299},{-1230,300,225,285},
        {-1200,200,256,374},{-1200,270,227,332},{-1190,110,248,392},{-1150,200,274,383},
        {-1100,100,300,410},{-1100,200,267,378},{-1000,0,327,447},{-1000,50,334,433},
        {-1000,100,313,415},{-990,80,323,426},{-900,-50,379,482},{-900,0,369,457},
        {-900,40,355,439},{-900,50,354,428},{-850,220,386,335},{-840,-100,399,525},
        {-840,0,384,461},{-840,40,391,437},{-830,-500,405,713},{-830,-400,409,655},
        {-830,-300,412,591},{-830,-200,406,545},{-830,-100,382,493},{-820,-100,401,517},
        {-820,230,414,341},{-810,240,414,341},{-800,-500,419,749},{-800,-400,425,667},
        {-800,50,389,438},{-800,150,399,374},{-790,-300,434,609},{-790,82,412,437},
        {-790,90,420,415},{-780,-200,424,568},{-780,90,434,399},{-780,150,425,391},
        {-770,-540,411,785},{-760,210,455,363},{-750,-580,434,798},{-750,170,432,385},
        {-750,300,454,340},{-730,300,457,340},{-720,200,457,361},{-720,250,476,322},
        {-720,320,483,310},{-680,-590,483,804},{-660,240,507,345},{-660,340,508,294},
        {-650,310,497,311},{-650,420,515,270},{-600,-580,501,800},{-600,-560,526,780},
        {-600,300,530,315},{-600,400,542,268},{-600,410,545,269},{-550,-480,534,738},
        {-550,-380,544,685},{-510,-360,550,684},{-500,320,565,304},{-480,-350,587,662},
        {-480,440,584,251},{-450,480,593,223},{-410,-300,635,616},{-400,-510,636,738},
        {-400,-400,653,715},{-400,-350,635,705},{-400,-220,662,615},{-400,390,624,255},
        {-400,400,624,246},{-320,-150,681,551},{-300,-200,689,580},{-300,-160,691,558},
        {-300,-30,691,493},{-300,330,668,297},{-280,30,677,463},{-280,460,667,238},
        {-260,400,697,247},{-250,-100,716,547},{-250,540,668,187},{-220,130,673,391},
        {-210,20,696,475},{-210,50,674,458},{-210,340,700,297},{-200,-470,766,731},
        {-200,-400,750,721},{-200,-350,751,706},{-200,-220,756,622},{-200,-90,728,532},
        {-200,20,693,476},{-200,100,692,429},{-200,180,683,395},{-200,230,679,351},
        {-200,280,683,323},{-200,380,708,265},{-200,420,676,246},{-190,50,703,445},
        {-190,180,686,407},{-180,0,734,497},{-180,280,700,334},{-170,330,740,307},
        {-160,450,706,227},{-150,60,718,456},{-150,380,727,264},{-130,370,744,289},
        {-120,380,736,279},{-120,420,737,244},{-110,360,751,295},{-110,460,737,246},
        {-100,-30,772,501},{-100,450,745,230},{-80,0,774,491},{-80,480,749,224},
        {-50,350,770,295},{-50,490,770,220},{-50,600,784,133},{-40,350,773,295},
        {-30,490,786,217},{-20,350,796,297},{-20,360,796,297},{-20,500,802,215},
        {0,-400,846,727},{0,-390,846,715},{0,-380,847,719},{0,-350,853,715},
        {0,-280,834,665},{0,30,800,480},{0,500,825,211},{20,520,832,192},
        {30,520,834,190},{40,380,836,281},{50,540,840,181},{70,380,851,279},
        {70,400,841,268},{70,550,843,179},{85,540,851,190},{110,380,875,284},
        {120,350,902,301},{150,-370,872,713},{200,-380,898,726},{200,-360,905,715},
        {220,350,938,295},{230,340,929,305},{240,360,947,294},{270,330,966,313},
        {310,-360,974,699},{320,310,985,334},{320,320,978,321},{330,290,996,351},
        {330,300,988,340},{360,270,1009,370},{390,190,1029,410},{400,-380,1024,725},
        {400,-360,1024,713},{400,-340,1010,690},{430,-150,1021,605},{430,-100,1022,566},
        {440,120,1039,423},{490,40,1067,486},{500,-100,1081,548},{520,140,1085,408},
        {530,100,1091,451},{530,140,1099,413},{530,250,1091,349},{560,120,1124,420},
        {570,270,1107,350},{580,250,1117,362},{600,-380,1135,725},{600,-370,1135,719},
        {600,-300,1137,653},{600,-200,1140,588},{600,140,1154,428},{600,180,1138,396},
        {600,190,1138,394},{610,210,1136,378},{630,180,1150,400},{660,100,1153,438},
        {680,150,1169,420},{700,60,1180,458},{700,70,1173,454},{700,80,1175,445},
        {700,150,1172,416},{750,50,1200,470},{780,40,1218,474},{800,-380,1253,734},
        {800,-300,1248,664},{800,-200,1249,610},{800,40,1223,477},{800,50,1224,468},
        {850,50,1247,461},{860,60,1256,455},{880,90,1261,433},{900,-200,1285,599},
        {900,-100,1280,539},{900,0,1273,490},{900,100,1271,429},{900,150,1275,411},
        {950,-70,1310,546},{950,80,1304,452},{950,90,1305,454},{960,60,1304,452},
        {1000,-380,1370,739},{1000,-350,1368,726},{1000,-300,1320,670},{1000,-100,1328,562},
        {1050,-70,1371,524},{1050,0,1346,498},{1060,0,1374,514},{1070,-40,1353,534},
        {1080,-50,1370,493},{1080,60,1378,464},{1100,30,1368,480},{1100,50,1371,465},
        {1150,80,1400,439},{1150,100,1398,438},{1150,110,1394,431},{1150,150,1410,411},
        {1150,170,1410,412},{1150,200,1421,396},{1200,-400,1485,768},{1200,-390,1490,758},
        {1200,-380,1491,748},{1200,70,1435,452},{1200,120,1410,432},{1200,180,1441,393},
        {1200,200,1461,385},{1200,210,1455,377},{1200,220,1476,394},{1220,230,1459,381},
        {1250,0,1467,471},{1250,40,1444,459},{1250,200,1485,383},{1300,-400,1528,771},
        {1300,-100,1495,531},{1300,40,1491,473},{1300,200,1495,374},{1300,250,1504,373},
        {1400,-400,1562,776},{1400,240,1545,374},{1400,300,1547,343},{1400,330,1529,345},
        {1420,-100,1543,546},{1500,-400,1599,750},{1510,-130,1587,556},{1510,320,1604,314},
        {1520,-390,1610,744},{1530,-380,1616,745},{1550,-200,1625,580},{1580,-300,1631,663},
    };
    for(size_t k=0;k<sizeof(channels)/sizeof(*channels);k++)
        if(channels[k].lon==lon&&channels[k].lat==lat)
            return atlasPoint(CGPointMake(channels[k].x,channels[k].y));
    return atlasPoint(CGPointMake((lon+1800)*1729./3600,480-lat*0.59));
}

static CGPoint geoPoint(Machine *m,uint32_t addr){
    return CGPointMake((int32_t)L(addr),(int32_t)L(addr+4));
}

// Some straight legs of the simulation cut across peninsulas on the
// illustrated map. Split them in both coordinate systems, so the ship
// follows the same course as the dashes in either direction.
static CGPoint offshoreBend(CGPoint a,CGPoint b){
    if(a.x>b.x){CGPoint tmp=a;a=b;b=tmp;}
    if(b.x==1050&&b.y==0&&((a.x==950&&(a.y==80||a.y==90))||(a.x==960&&a.y==60)))
        return CGPointMake(1322,480); // Malacca
    if(a.x==440&&a.y==120&&b.x==780&&b.y==40)return CGPointMake(1090,404); // Horn of Africa
    if(a.x==950&&a.y==-70&&b.x==1050&&b.y==-70)return CGPointMake(1351,537); // Sunda Strait
    if(a.x==-1300&&a.y==400&&b.x==-1231&&b.y==493)return CGPointMake(221,205); // Vancouver Island
    return CGPointZero;
}

static Passage passageFor(Game *g,Vessel v){
    Machine *m=&g->cpu;
    Passage result={.count=1,.ship=waypoint(v.lon,v.lat)};
    if(!v.direction||v.route<1||v.route>55){
        if(v.port>=1&&v.port<=PortCount)result.ship=atlasPoint(ports[v.port]);
        return result;
    }
    // The game stores each passage once. Its signed direction chooses
    // the order of the ports and of the intermediate lon/lat pairs.
    uint32_t record=A4-0x1a72+20*v.route,via=L(record);
    int a=B(record+4),b=B(record+5);
    if(a<1||a>PortCount||b<1||b>PortCount||!via||via>RAM_SIZE-8*MaxPassage)return result;
    CGPoint geo[MaxPassage],chart[MaxPassage];
    int n=1;
    geo[0]=geoPoint(m,A4-0x36da+64*a);
    chart[0]=atlasPoint(ports[a]);
    while(n<MaxPassage-1&&(L(via)||L(via+4))){
        geo[n]=geoPoint(m,via);
        chart[n]=waypoint(geo[n].x,geo[n].y);
        via+=8;n++;
    }
    geo[n]=geoPoint(m,A4-0x36da+64*b);
    chart[n]=atlasPoint(ports[b]);
    for(int k=0;k<n&&n+1<MaxPassage;k++){
        CGPoint bend=offshoreBend(geo[k],geo[k+1]);
        if(CGPointEqualToPoint(bend,CGPointZero))continue;
        bend=atlasPoint(bend);
        double first=hypot(bend.x-chart[k].x,bend.y-chart[k].y);
        double last=hypot(bend.x-chart[k+1].x,bend.y-chart[k+1].y);
        double t=first/(first+last);
        memmove(geo+k+2,geo+k+1,(n-k)*sizeof(*geo));
        memmove(chart+k+2,chart+k+1,(n-k)*sizeof(*chart));
        geo[k+1]=CGPointMake(geo[k].x+t*(geo[k+2].x-geo[k].x),geo[k].y+t*(geo[k+2].y-geo[k].y));
        chart[k+1]=bend;
        n++;k++;
    }
    // Locate the current leg in game coordinates, then interpolate on
    // the illustration. Unwrap the Pacific seam in both coordinate spaces.
    double best=DBL_MAX,width=mapCoordinates.size.width;
    int leg=0;
    for(int k=0;k<n;k++){
        double dx=remainder(geo[k+1].x-geo[k].x,3600),dy=geo[k+1].y-geo[k].y;
        double px=remainder(v.lon-geo[k].x,3600),py=v.lat-geo[k].y;
        double t=(px*dx+py*dy)/MAX(1.,dx*dx+dy*dy);
        t=MAX(0.,MIN(1.,t));
        double distance=hypot(px-dx*t,py-dy*t);
        if(distance>=best)continue;
        best=distance;leg=k;
        result.ship=CGPointMake(chart[k].x+t*remainder(chart[k+1].x-chart[k].x,width),
                                   chart[k].y+t*(chart[k+1].y-chart[k].y));
    }
    // Anchor the dash phase at departure. The ship travels over the
    // complete course, including the part that it has already covered.
    int step=v.direction>0?1:-1;
    result.origin=step>0?a:b;
    result.destination=step>0?b:a;
    result.path[0]=chart[step>0?0:n];
    for(int k=1;k<=n;k++){
        CGPoint p=chart[step>0?k:n-k],last=result.path[k-1];
        p.x=last.x+remainder(p.x-last.x,width);
        result.path[k]=p;
    }
    result.count=n+1;
    int segment=step>0?leg:n-1-leg;
    for(int k=segment;k<n;k++){
        double dx=result.path[k+1].x-result.path[segment].x;
        if(fabs(dx)>0.25){result.west=dx<0;break;}
    }
    return result;
}

static CGPoint wrappedPosition(CGPoint p){
    double left=CGRectGetMinX(mapCoordinates),w=mapCoordinates.size.width;
    p.x-=floor((p.x-left)/w)*w;
    return p;
}

static const CGFloat courseHalfDash=0.115,courseWidth=0.83,courseRim=0.14;
// Sample the clean, unlabelled bridge artwork, before pins and ships.
// A round-ended dash needs the entire footprint (plus antialiasing) clear
// of land. Leave gaps where the painting closes a real canal or strait.
static BOOL openWater(Artwork chart,CGPoint p){
    if(!chart.data)return NO;
    int pitch=chart.width*HDScale;
    double x=(bridgeMap.origin.x+(p.x-mapCoordinates.origin.x)*bridgeMap.size.width/mapCoordinates.size.width)*HDScale;
    double y=(bridgeMap.origin.y+(p.y-mapCoordinates.origin.y)*bridgeMap.size.height/mapCoordinates.size.height)*HDScale;
    int radius=ceil((courseHalfDash+(courseWidth+courseRim)*0.5)*HDScale)+1;
    int left=(int)x-radius,top=(int)y-radius;
    if(left<0||top<0||left+2*radius>=pitch||top+2*radius>=chart.height*HDScale)return NO;
    for(int j=top;j<=top+2*radius;j++){
        const uint32_t *row=chart.data+j*pitch;
        for(int i=left;i<=left+2*radius;i++){
            int r=row[i]&255,g=row[i]>>8&255,b=row[i]>>16&255;
            if(r>=140||b<=r+22||b<g-15||100*b<=118*r){
                double dx=i+0.5-x,dy=j+0.5-y;
                if(dx*dx+dy*dy<=radius*radius)return NO;
            }
        }
    }
    return YES;
}

static void drawCourse(CGContextRef ctx,const Passage *passage,Artwork chart){
    if(passage->count<2)return;
    const CGFloat pitch=2.06;
    CGPoint ship=wrappedPosition(passage->ship);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,mapCoordinates);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGContextSetLineWidth(ctx,courseWidth);
    // Keep the cadence through corners, omitted dashes and the Pacific seam.
    CGFloat next=courseHalfDash;
    CGContextBeginPath(ctx);
    for(int i=1;i<passage->count;i++){
        CGPoint a=passage->path[i-1],b=passage->path[i];
        CGFloat dx=b.x-a.x,dy=b.y-a.y,len=hypot(dx,dy);
        if(len<=0)continue;
        dx/=len;dy/=len;
        for(;next<len;next+=pitch){
            CGPoint p=wrappedPosition(CGPointMake(a.x+dx*next,a.y+dy*next));
            if(hypot((p.x-ship.x)/6.7,(p.y-ship.y)/3.45)<1||!openWater(chart,p))continue;
            CGContextMoveToPoint(ctx,p.x-dx*courseHalfDash,p.y-dy*courseHalfDash);
            CGContextAddLineToPoint(ctx,p.x+dx*courseHalfDash,p.y+dy*courseHalfDash);
        }
        next-=len;
    }
    // A crisp outline fits inside the tested footprint even on a bright reef.
    CGContextReplacePathWithStrokedPath(ctx);
    fill(ctx,0xfffdf7);
    stroke(ctx,0x022232,courseRim);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    CGContextRestoreGState(ctx);
}

static int hoverPort(Game *game){
    CGPoint p=CGPointMake((game->x+0.5-bridgeMap.origin.x)*mapCoordinates.size.width/bridgeMap.size.width+mapCoordinates.origin.x,
                          (game->y+0.5-bridgeMap.origin.y)*mapCoordinates.size.height/bridgeMap.size.height+mapCoordinates.origin.y);
    int hit=0;
    CGFloat distance=2.7;
    for(int port=1;port<=PortCount;port++){
        CGPoint q=atlasPoint(ports[port]);
        CGFloat d=hypot(q.x-p.x,q.y-p.y);
        if(d<distance){hit=port;distance=d;}
    }
    return hit;
}

static NSString *portTitle(Machine *m,int port){
    return [NSString stringWithCString:str(L(A4-0x36de +64*port)) encoding:NSISOLatin1StringEncoding];
}

static NSString *companyCash(Game *g){
    Machine *m=&g->cpu;
    int64_t dollars=(int32_t)L(g->scene->company+0x2c)*1000LL;
    return ledgerAmount([NSString stringWithFormat:@"$ %lld",dollars],g->german);
}

static BOOL companyHeader(CGContextRef ctx,Game *g,NSString *text,CGRect rect){
    Machine *m=&g->cpu;
    uint32_t owner=g->scene->company;
    if(!owner)return NO;
    NSRange cash=[text rangeOfString:g->german?@" Mio$:":@" Million$:" options:NSBackwardsSearch];
    if(cash.location==NSNotFound)return NO;
    NSString *company=[NSString stringWithCString:str(owner+0x1c) encoding:NSISOLatin1StringEncoding];
    int port=B(owner+0x28);
    if(!company||port<1||port>PortCount)return NO;
    NSString *city=portTitle(m,port);
    NSString *prefix=[NSString stringWithFormat:@"%@ %.3s: ",company,city.UTF8String];
    if(![text hasPrefix:prefix]||cash.location<=prefix.length)return NO;
    NSString *ships=[text substringWithRange:NSMakeRange(prefix.length,cash.location-prefix.length)];
    NSString *name=[NSString stringWithFormat:@"%@  ·  %@  ·  %@",company,city,gameText(ships)];
    CGRect left,right;
    CGRectDivide(rect,&right,&left,97,CGRectMaxXEdge);
    left.size.width-=5;
    rowText(ctx,name,left,9.5,0xfff9ec,NO,NO);
    rowText(ctx,companyCash(g),right,9.6,0xfff9ec,YES,YES);
    return YES;
}

// Classic formats the three port fields with %3.3s into small stack buffers.
// Expand them only at draw time, leaving the original buffers and UI intact.
static NSString *shipInfoLine(Machine *m,NSString *text,int row){
    if(row<1||row>3)return text;
    NSRange gap=[text rangeOfString:@" " options:NSBackwardsSearch];
    if(gap.location==NSNotFound||text.length-NSMaxRange(gap)!=3)return text;
    NSString *code=[text substringFromIndex:NSMaxRange(gap)];
    NSString *prefix=[[text substringToIndex:gap.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if(!([prefix isEqualToString:@"von"]||[prefix isEqualToString:@"from"]||
         [prefix isEqualToString:@"nach"]||[prefix isEqualToString:@"to"]||
         [prefix isEqualToString:@"Hafen:"]||[prefix isEqualToString:@"Mooring:"]))return text;
    for(int port=1;port<=PortCount;port++){
        NSString *name=portTitle(m,port);
        if([name hasPrefix:code])return [NSString stringWithFormat:@"%@ %@",prefix,name];
    }
    return text;
}

static void drawFleet(CGContextRef ctx,Game *g,Canvas *canvas,Artwork chart){
    Scene *s=g->scene;
    Machine *m=&g->cpu;
    Passage fleet[MaxVessels];
    CGRect taken[MaxVessels+PortCount+32];
    int occupied=0;
    for(int i=0;i<s->vesselCount;i++){
        fleet[i]=passageFor(g,s->vessels[i]);
        drawCourse(ctx,&fleet[i],chart);
        CGPoint p=wrappedPosition(fleet[i].ship);
        taken[occupied++]=CGRectMake(p.x-7,p.y-5,14,9);
    }
    for(int port=1;port<=PortCount;port++)
        portPin(ctx,atlasPoint(ports[port]));
    for(int i=0;i<s->harbourCount;i++){
        Harbour h=s->harbours[i];
        if(h.x<6||h.y<18||h.x>239||h.y>137)continue;
        CGRect box=CGRectMake(h.x,h.y,h.number==10?13:9,10);
        if(canvas->cells[(h.y+1)*WIDTH+h.x+3].label)continue;
        if(isTelex(canvas)&&CGRectIntersectsRect(box,CGRectMake(68,45,199,112)))continue;
        taken[occupied++]=box;
        rounded(ctx,box,3.8,0x041c2d,0xf5c774);
        words(ctx,[NSString stringWithFormat:@"%d",h.number],box,6.6,0xfff5dd,YES);
    }
    int port=hoverPort(g);
    if(port&&!isTelex(canvas)){
        CGPoint target=atlasPoint(ports[port]);
        NSString *name=portTitle(m,port);
        CGFloat w=MIN(52,5+ceil([name sizeWithAttributes:@{NSFontAttributeName:hdFont(5.3,YES)}].width));
        CGRect labels[]={
            CGRectMake(target.x-w*0.5,target.y-12.4,w,8.5),
            CGRectMake(target.x-w*0.5,target.y+3.9,w,8.5),
            CGRectMake(target.x-w-3.9,target.y-4.25,w,8.5),
            CGRectMake(target.x+3.9,target.y-4.25,w,8.5)
        };
        for(int j=0;j<4;j++){
            CGRect box=labels[j];
            if(!CGRectContainsRect(CGRectInset(mapCoordinates,1,1),box))continue;
            BOOL available=YES;
            for(int k=0;k<occupied;k++)
                if(CGRectIntersectsRect(taken[k],CGRectInset(box,-0.6,-0.6))){available=NO;break;}
            if(!available)continue;
            rounded(ctx,box,2,0x071c2a,0xffcf6e);
            words(ctx,name,CGRectInset(box,2,0),5.3,0xffefc9,YES);
            taken[occupied++]=box;
            break;
        }
    }
    for(int i=0;i<s->vesselCount;i++){
        CGPoint p=wrappedPosition(fleet[i].ship);
        p.x=MAX(CGRectGetMinX(mapCoordinates)+7,MIN(CGRectGetMaxX(mapCoordinates)-7,p.x));
        drawFreighter(ctx,p,fleet[i].west);
    }
}

// The shadow blur on these two bezels is much more expensive than the
// moving instruments. Render each permanent frame once at full resolution.
static void instrumentFrame(CGContextRef ctx,CGRect box,CGImageRef *cache,BOOL alert){
    CGRect bounds=CGRectIntegral(CGRectInset(box,-6,-6));
    if(!*cache){
        size_t w=bounds.size.width*HDScale,h=bounds.size.height*HDScale;
        CGContextRef face=CGBitmapContextCreate(NULL,w,h,8,w*4,CGBitmapContextGetColorSpace(ctx),
                                               kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
        if(!face){panelFrame(ctx,box,alert);return;}
        CGContextTranslateCTM(face,0,h);
        CGContextScaleCTM(face,HDScale,-HDScale);
        panelFrame(face,CGRectOffset(box,-bounds.origin.x,-bounds.origin.y),alert);
        *cache=CGBitmapContextCreateImage(face);
        CGContextRelease(face);
    }
    if(!*cache){panelFrame(ctx,box,alert);return;}
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,bounds.origin.x,CGRectGetMaxY(bounds));
    CGContextScaleCTM(ctx,1,-1);
    CGContextDrawImage(ctx,CGRectMake(0,0,bounds.size.width,bounds.size.height),*cache);
    CGContextRestoreGState(ctx);
}

// Follow the raft's own fixed-point drift, independent of the player's ship.
// Keep the reflective bands and inflatable collar inside its 11-pixel footprint.
static void drawLifeRaft(CGContextRef ctx,Manoeuvre pose){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,pose.raftX+0.5,pose.raftY+0.5);
    CGContextSetLineJoin(ctx,kCGLineJoinRound);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    CGPoint rim[]={{-2,-4.25},{2,-4.25},{4.25,-2},{4.25,2},
                   {2,4.25},{-2,4.25},{-4.25,2},{-4.25,-2}};
    CGContextSaveGState(ctx);
    castShadow(ctx,0.2,0.55,0.5,0.85);
    CGContextAddLines(ctx,rim,8);CGContextClosePath(ctx);
    fill(ctx,0x42321e);stroke(ctx,0x382012,2.4);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    CGContextRestoreGState(ctx);
    for(int i=0;i<3;i++){
        CGContextAddLines(ctx,rim,8);CGContextClosePath(ctx);
        stroke(ctx,(unsigned[]){0xd26605,0xffbb0b,0xffea65}[i],2.1-0.68*i);
        CGContextStrokePath(ctx);
        CGContextTranslateCTM(ctx,0,-0.13);
    }
    CGContextTranslateCTM(ctx,0,0.39);
    CGContextSaveGState(ctx);
    for(int i=0;i<4;i++){
        fill(ctx,0x4e3019);CGContextFillRect(ctx,CGRectMake(-0.74,-5.34,1.48,2.13));
        fill(ctx,0xfffce4);CGContextFillRect(ctx,CGRectMake(-0.44,-5.22,0.88,1.9));
        stroke(ctx,0x89550d,0.24);lineSegment(ctx,2.31,-5,1.57,-3.38);
        CGContextRotateCTM(ctx,M_PI_2);
    }
    CGContextRestoreGState(ctx);
    // Seated survivor in an orange life jacket, signalling with both arms.
    rounded(ctx,CGRectMake(-1.32,-0.38,2.64,2.35),0.7,0xff670e,0x1f1810);
    CGFloat signal=0.46*sin(pose.elapsed*(2*M_PI/54.));
    for(int side=-1;side<=1;side+=2){
        stroke(ctx,0xffb05c,0.7);lineSegment(ctx,side,0.2,2*side,-1.62+signal);
        stroke(ctx,0xfff7ca,0.42);lineSegment(ctx,side*0.68,0.63,side*0.68,1.33);
    }
    fill(ctx,0xffc28b);CGContextFillEllipseInRect(ctx,CGRectMake(-0.98,-1.66,1.96,2.04));
    fill(ctx,0x271912);CGContextFillEllipseInRect(ctx,CGRectMake(-0.9,-1.25,1.8,1.55));
    CGContextRestoreGState(ctx);
}

// The glass is placed by the individual harbour layout. Keep the two
// bulbs and the digital readout on the same 50 Hz clock as the manoeuvre.
static void drawHourglass(CGContextRef ctx,Manoeuvre m,CGImageRef *frames){
    if(!m.limit||(unsigned)m.timerX>=WIDTH||(unsigned)m.timerY>=HEIGHT)return;
    // Some original layouts put the last rows below the visible bitmap.
    m.timerX=MIN(m.timerX,WIDTH-25);
    m.timerY=MIN(m.timerY,HEIGHT-48);
    if(m.timerY+48>75)m.timerX=MIN(m.timerX,275-25-2);
    unsigned left=m.limit-MIN(m.elapsed,m.limit);
    CGFloat remaining=(CGFloat)left/m.limit;
    unsigned seconds=(left+49)/50;
    unsigned sand=remaining<=0.15?0xff844b:0xffce68;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,m.timerX,m.timerY);
    BOOL alert=remaining<=0.15;
    instrumentFrame(ctx,CGRectMake(0.1,0.1,24.8,47.8),&frames[alert?1:0],alert);
    rounded(ctx,CGRectMake(1.7,36.6,21.6,9.3),1.6,0x041321,0xaa7b41);
    words(ctx,[NSString stringWithFormat:@"%02u:%02u",seconds/60,seconds%60],
          CGRectMake(2.6,36.6,19.8,9.3),7.1,remaining<=0.15?0xff9563:0xffedc4,YES);
    CGContextTranslateCTM(ctx,12.5,19);
    for(int i=0;i<2;i++){
        CGContextSaveGState(ctx);
        if(i)CGContextRotateCTM(ctx,M_PI);
        CGContextMoveToPoint(ctx,-8.25,-14.5);
        CGContextAddLineToPoint(ctx,8.25,-14.5);
        CGContextAddCurveToPoint(ctx,8.25,-6.8,1.3,-4.8,0.55,0);
        CGContextAddLineToPoint(ctx,-0.55,0);
        CGContextAddCurveToPoint(ctx,-1.3,-4.8,-8.25,-6.8,-8.25,-14.5);
        CGContextClosePath(ctx);
        CGPathRef bulb=CGContextCopyPath(ctx);
        CGContextClip(ctx);
        enamel(ctx,CGRectMake(-9,-15,18,16),0,0x173b51,0x051622);
        fill(ctx,sand);
        if(!i){
            CGFloat h=14.2*sqrt(remaining);
            CGContextFillRect(ctx,CGRectMake(-9,-h,18,h));
        }else{
            CGFloat h=14.2*(1-sqrt(remaining));
            CGFloat peak=MIN(2.4,MIN(h,14.2-h));
            CGContextMoveToPoint(ctx,-9,-15);
            CGContextAddLineToPoint(ctx,-9,-14.5+h);
            CGContextAddQuadCurveToPoint(ctx,0,-14.5+h+2*peak,9,-14.5+h);
            CGContextAddLineToPoint(ctx,9,-15);
            CGContextFillPath(ctx);
            if(left&&m.elapsed){
                CGContextFillRect(ctx,CGRectMake(-0.2,-14.5,0.4,15));
                fill(ctx,0xfff0ae);
                for(int j=0;j<4;j++)CGContextFillEllipseInRect(ctx,CGRectMake(-0.32,-(m.elapsed%14)*0.25-j*3.5,0.64,0.7));
            }
        }
        stroke(ctx,0xfff3c7,0.4);
        lineSegment(ctx,-6.6,-13.1,-6.1,-10.9);
        CGContextRestoreGState(ctx);
        CGContextAddPath(ctx,bulb);
        stroke(ctx,0xaed8df,0.39);CGContextStrokePath(ctx);
        CGPathRelease(bulb);
        if(!i)for(int side=-1;side<=1;side+=2)
            enamel(ctx,CGRectMake(9.15*side-0.53,-14.6,1.06,29.2),0.45,0xf5c574,0x9d672f);
        enamel(ctx,CGRectMake(-10.2,i?14:-15.8,20.4,1.8),0.65,0xffe6a1,0xab6726);
    }
    CGContextRestoreGState(ctx);
}

// One complete turn corresponds to the game's 72 daily steps.
enum { DayDivisions=72 };
static const CGPoint dialCenter={1296,349.5};

// Swap the illuminated and unlit key caps, retaining the original numerals.
// The centre of each cap has a dark face with a light foreground glyph.
static void lightWeekday(uint8_t *pixels,size_t stride,int weekday){
    if(weekday==0)return;
    for(int y=121;y<310;y++)for(int x=-99;x<99;x++){
        uint8_t *lit=pixels+y*stride+(keyCenters[0]+x)*4;
        uint8_t *off=pixels+y*stride+(keyCenters[1]+x)*4;
        uint8_t *chosen=pixels+y*stride+(keyCenters[weekday]+x)*4;
        if(abs(x)<49&&y>=160&&y<=270){
            CGFloat a=MIN(1,MAX(0,(lit[0]-3)/225.));
            CGFloat b=MIN(1,MAX(0,(chosen[0]-17)/229.));
            CGFloat glow=MAX(0,1.0-x*x/4900.-(y-215)*(y-215)/4900.);
            lit[0]=16+232*a;lit[1]=19+217*a;lit[2]=22+181*a;
            CGFloat cyan=51+67*glow;
            chosen[0]=2+230*b;chosen[1]=chosen[2]=cyan+(255-cyan)*b;
        }else{
            uint8_t cap[4];
            memcpy(cap,lit,4);
            memcpy(lit,off,4);
            memcpy(chosen,cap,4);
        }
    }
}

// Reuse the green switch's reflections for the red stop state. Sample
// the clear enamel on either side of the lettering for the centre.
static void stopSwitch(CGContextRef ctx,uint8_t *pixels,size_t stride){
    for(int y=201;y<=550;y++){
        uint8_t *row=pixels+y*stride;
        uint8_t left[3],right[3];
        memcpy(left,row+205*4,3);
        memcpy(right,row+851*4,3);
        for(int x=151;x<=895;x++){
            uint8_t *p=row+4*x;
            int edge=MIN(MIN(x-205,851-x),MIN(y-262,485-y));
            if(edge>0){
                CGFloat a=MIN(1,edge/32.),u=(x-205)/646.;
                for(int c=0;c<3;c++)
                    p[c]=p[c]*(1-a)+a*((1-u)*left[c]+u*right[c]);
            }
            int green=p[1]-MAX(p[0],p[2]);
            if(green>0){
                p[0]=MIN(255,p[0]+green*1.72);
                p[1]-=green*0.93;
                p[2]+=green*0.025;
            }
        }
    }
    CGContextSaveGState(ctx);
    castShadow(ctx,0.12,0.27,0.31,0.92);
    enamel(ctx,CGRectMake(257,314,117,117),6,0xfffef0,0xfdf6ca);
    words(ctx,@"STOP",CGRectMake(414,287,374,171),174,0xfffbdc,YES);
    CGContextRestoreGState(ctx);
}

// Only the switch, weekday and a singular/plural change invalidate
// the cached panel. The counters, hand and level bars are live each frame.
static CGImageRef newConsole(CGContextRef ctx,CGImageRef source,BOOL running,int weekday,
                             BOOL german,BOOL oneWeek,BOOL oneYear){
    if(!source)return NULL;
    size_t w=CGImageGetWidth(source),h=CGImageGetHeight(source);
    if(w!=4232||h!=720)return NULL;
    CGContextRef plate=CGBitmapContextCreate(NULL,w,h,8,w*4,CGBitmapContextGetColorSpace(ctx),
                                            kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    if(!plate)return NULL;
    CGContextDrawImage(plate,CGRectMake(0,0,w,h),source);
    CGContextFlush(plate);
    uint8_t *pixels=CGBitmapContextGetData(plate);
    size_t stride=CGBitmapContextGetBytesPerRow(plate);
    // The lower half has the same ticks with no printed hands. Reflect
    // it inside the glass only, leaving the brass bezel untouched.
    for(int y=121;y<350;y++){
        int r=(int)sqrt(229*229-(350-y)*(350-y));
        memcpy(pixels+y*stride+(1296-r)*4,pixels+(699-y)*stride+(1296-r)*4,8*r);
    }
    lightWeekday(pixels,stride,weekday);
    // Blank the demonstration counters and level strip from the adjacent
    // unlit glass. Leave the inset rims and the split between digits intact.
    for(int y=418;y<553;y++){
        uint8_t *row=pixels+y*stride;
        memcpy(row+1871*4,row+1746*4,111*4);
        memcpy(row+2661*4,row+2531*4,112*4);
    }
    for(int y=160;y<567;y++){
        uint8_t *row=pixels+y*stride;
        memcpy(row+3326*4,row+3472*4,124*4);
    }
    CGContextTranslateCTM(plate,0,h);
    CGContextScaleCTM(plate,1,-1);
    if(running)stopSwitch(plate,pixels,stride);
    for(int i=0;i<2;i++){
        BOOL singular=i?oneYear:oneWeek;
        if(german&&!singular)continue;
        // Carry the horizontal grain across translated legends.
        int x=i?2826:2033,width=i?264:328;
        for(int y=430;y<534;y++){
            uint8_t *row=pixels+y*stride;
            memcpy(row+x*4,pixels+(391+y%32)*stride+x*4,width*4);
        }
        NSString *label=i?(german?@"JAHR":singular?@"YEAR":@"YEARS"):
                          (german?@"WOCHE":singular?@"WEEK":@"WEEKS");
        CGContextSaveGState(plate);
        castShadow(plate,0.12,0.24,0.3,1);
        words(plate,label,CGRectMake(x+16,421,width-32,119),94,0xffedc4,YES);
        CGContextRestoreGState(plate);
    }
    CGImageRef result=CGBitmapContextCreateImage(plate);
    CGContextRelease(plate);
    return result;
}

// Fit the Classic chart (253..314,154..197) inside the brass bezel.
// The game uses four 13-pixel slots: seven pixels of company colour,
// three of grey shadow, then a gap. Preserve every row, including losses.
static void playerBars(CGContextRef ctx,const uint8_t *indices,const uint16_t *palette){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,3290,131);
    CGContextScaleCTM(ctx,824.0/62,465.0/44);
    CGContextTranslateCTM(ctx,-253,-154);
    CGContextSetShouldAntialias(ctx,false);
    // When the values straddle zero, the game draws a baseline first.
    for(int y=159;y<=194;y++){
        if(indices[y*WIDTH+257]!=6)continue;
        fill(ctx,paletteRGB(palette[6]));
        CGContextFillRect(ctx,CGRectMake(257,y,56,1));
    }
    for(int player=0;player<4;player++){
        int x=261+13*player,pen=20+player;
        int y=159;
        while(y<=194){
            if(indices[y*WIDTH+x]!=pen){y++;continue;}
            int top=y;
            while(y<=194&&indices[y*WIDTH+x]==pen)y++;
            fill(ctx,paletteRGB(palette[pen]));
            CGContextFillRect(ctx,CGRectMake(x,top,7,y-top));
            fill(ctx,paletteRGB(palette[13]));
            CGContextFillRect(ctx,CGRectMake(x+7,top,3,y-top));
        }
    }
    CGContextRestoreGState(ctx);
}

static void chronometer(CGContextRef ctx,unsigned step){
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,dialCenter.x,dialCenter.y);
    castShadow(ctx,0.21,0.3,0.55,0.95);
    CGContextSaveGState(ctx);
    CGContextRotateCTM(ctx,step*(2*M_PI/DayDivisions));
    const CGPoint hand[]={{-9,0},{-4.3,-190},{0,-210},{4.3,-190},{9,0}};
    CGContextAddLines(ctx,hand,5);
    CGContextClosePath(ctx);
    fill(ctx,0xfff1c6);
    stroke(ctx,0xa97d38,1.4);
    CGContextDrawPath(ctx,kCGPathFillStroke);
    CGContextSetShadowWithColor(ctx,CGSizeZero,0,NULL);
    stroke(ctx,0xfffef6,3.8);
    lineSegment(ctx,-4,-14,-1.7,-185);
    CGContextRestoreGState(ctx);
    CGRect hub=CGRectMake(-22,-22,44,44);
    fill(ctx,0x331600);
    CGContextFillEllipseInRect(ctx,hub);
    CGContextAddEllipseInRect(ctx,CGRectInset(hub,2,2));
    CGContextClip(ctx);
    sheen(ctx,hub,NO,(unsigned[]){0xffedb6,0xfcc056,0x693606,0xd78d2e},4);
    CGContextAddEllipseInRect(ctx,CGRectInset(hub,6,6));
    CGContextClip(ctx);
    sheen(ctx,CGRectInset(hub,6,6),NO,(unsigned[]){0xffe6a8,0xfffbe6,0xd59429,0x8e4a0a,0xffce6b},5);
    CGContextRestoreGState(ctx);
}

static void counterDigit(CGContextRef ctx,int digit,CGFloat x,CGFloat factor){
    static const unsigned masks[]={0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f};
    static const int segments[][3]={{0,-42,0},{23,-21,1},{23,21,1},{0,42,0},
                                    {-23,21,1},{-23,-21,1},{0,0,0}};
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,x,485);
    CGContextScaleCTM(ctx,factor,1);
    for(int i=0;i<7;i++)if(masks[digit]&(1<<i)){
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx,segments[i][0],segments[i][1]);
        CGFloat l=segments[i][2]?20:22;
        if(segments[i][2])CGContextRotateCTM(ctx,M_PI/2);
        CGPoint hex[]={{-l,0},{-l+6,-6.5},{l-6,-6.5},{l,0},{l-6,6.5},{-l+6,6.5}};
        CGContextAddLines(ctx,hex,6);
        CGContextClosePath(ctx);
        CGContextClip(ctx);
        sheen(ctx,CGRectMake(-l,-7,2*l,14),NO,(unsigned[]){0xc49449,0xffffee,0xffefb5,0xe6bf7d},4);
        CGContextRestoreGState(ctx);
    }
    CGContextRestoreGState(ctx);
}

static void counter(CGContextRef ctx,NSInteger n,CGFloat right){
    int digits=1;
    for(NSInteger t=n;t>=10;t/=10)digits++;
    CGFloat pitch=digits<3?127:254./digits;
    for(int i=0;i<digits;i++,n/=10)
        counterDigit(ctx,n%10,right-i*pitch,MIN(1.,pitch/70.));
}

@implementation HDView {
    NSString *folder;
    BOOL isGerman;
    int signFoot,currentPort;
    CGImageRef portImage,harbourShip,helmFrame,timerFrames[2],consoleSource,consolePlate;
    int consoleState,hoveredPort;
    Artwork art[PictureCount],globeAtlas,water,quay;
    CGImageRef rescues[5];
    Artwork cabin;
    Piece docks[DockCount];
    uint8_t dockIndex[PixelCount];
    CGImageRef sinkingHull,dolphin;
    int sinkingShip;
    uint32_t *underlay[PixelCount];
    int underStride[PixelCount];
    NSUInteger revision;
    CGContextRef ctx;
    uint32_t *surface;
    uint32_t *harbourBase,*cachedTile[PixelCount];
    uint32_t seaKey;
    uint32_t fallback[PixelCount];
    uint32_t oldFrame[PixelCount];
    uint8_t indices[PixelCount];
    uint16_t visibility[MaxLabels+1];
    PanelStyle panelStyle[MaxPanels+1];
    BrokerLayout broker;
    OfficePage office;
    BOOL shipMarket,marketNotice;
    uint32_t lastPressed;
    uint8_t controlArea[PixelCount];
    uint32_t *source[PixelCount];
    int stride[PixelCount];
    uint32_t background[PixelCount];
    int globeLongitude,globeLatitude;
    BOOL globeReady,globeVisible;
    CGPoint globeCenter;
    BOOL valid,signVisible;
    int signX,signY,lastFloor,lastOpening;
    unsigned dockAge,manoeuvreTick,eventTick,dayStep;
    uint32_t lastCash;
    CGImageRef eventFrame;
    CGRect eventBox;
    BOOL eventAlert;
}
- (instancetype)initWithResources:(const char *)resource german:(BOOL)german{
    if(!(self=[super init]))return nil;
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    surface=calloc(HDWidth*HDHeight,4);
    if(surface)ctx=CGBitmapContextCreate(surface,HDWidth,HDHeight,8,HDWidth*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    if(!ctx){CGColorSpaceRelease(space);return nil;}
    CGContextTranslateCTM(ctx,0,HDHeight);
    CGContextScaleCTM(ctx,HDScale,-HDScale);
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    NSString *base=[NSString stringWithUTF8String:resource];
    folder=[base stringByAppendingPathComponent:@"HD"];
    loadHDFonts(folder);
    isGerman=german;
    art[0]=loadArtwork(folder,0,WIDTH,HEIGHT,space,german);
    globeAtlas=loadWorldMap(folder,space,art[0]);
    art[GlobePicture]=(Artwork){calloc(GlobeSize*GlobeSize*HDScale*HDScale,4),GlobeSize,GlobeSize};
    CGColorSpaceRelease(space);
    return self;
}

// Decode only the illustrations used by the current screen. A full-size
// Retina background alone occupies 37 MB, so keep the two intro images
// together only while they are being blended.
- (void)prepareArt:(Canvas *)layer game:(Game *)g {
    BOOL needed[PictureCount]={0};
    for(int i=0;i<PixelCount;i++){
        unsigned p=layer->cells[i].picture;
        if(p>0&&p<=PictureCount)needed[p-1]=YES;
    }
    if(needed[11])needed[10]=YES;
    if(signVisible)needed[9]=needed[34]=YES;
    if(needed[9]&&!signVisible)needed[8]=YES;
    CGColorSpaceRef space=CGBitmapContextGetColorSpace(ctx);
    const int widths[]={236,195,166,197,165,191,162};
    const int heights[]={53,37,37,36,36,33,33};
    for(int id=1;id<35;id++){
        if((id>=11&&id<=15)||id==19||id==SinkingSprites)continue;
        if(!needed[id]){
            free(art[id].data);
            art[id]=(Artwork){0};
            continue;
        }
        if(art[id].data)continue;
        int w=WIDTH,h=HEIGHT;
        if(id==25){w=118;h=137;}
        if(id>=26&&id<=32){w=widths[id-26];h=heights[id-26];}
        if(id==33){w=30;h=22;}
        if(id==34){w=124;h=196;}
        art[id]=loadArtwork(folder,id,w,h,space,isGerman);
        if(id==34&&art[id].data){
            signFoot=h*HDScale;
            for(int y=signFoot-1;y>=0;y--){
                int covered=0;
                for(int x=0;x<w*HDScale;x++)
                    covered+=(art[id].data[y*w*HDScale+x]>>24)>127;
                if(covered>w*HDScale/10){signFoot=y+1;break;}
            }
        }
    }
    if(needed[6]&&!cabin.data){
        CGImageRef interior=imageFile(folder,@"scenes/lift.jpg");
        cabin=renderImage(interior,50,54,space,0);
        if(interior)CGImageRelease(interior);
    }
    if(needed[11]&&!rescues[0]){
        for(int i=0;i<5;i++){
            rescues[i]=imageFile(folder,[NSString stringWithFormat:@"events/rescue-%d.png",i]);
        }
    }
    if(!needed[12]&&harbourBase){
        free(harbourBase);harbourBase=NULL;seaKey=0;
        memset(cachedTile,0,sizeof(cachedTile));
    }
    if(needed[12]&&!water.data){
        loadDocks(&g->cpu,folder,space,docks,dockIndex);
        harbourShip=tightImage(imageFile(folder,@"harbour/freighter.png"));
        CGImageRef sea=imageFile(folder,@"harbour/water.jpg");
        CGImageRef land=imageFile(folder,@"harbour/quay.jpg");
        water=renderImage(sea,64,32,space,0);
        quay=renderImage(land,50,28,space,0);
        if(sea)CGImageRelease(sea);
        if(land)CGImageRelease(land);
    }
}
- (void)dealloc{
    if(ctx)CGContextRelease(ctx);
    free(surface);free(harbourBase);
    free(globeAtlas.data);
    free(water.data);free(quay.data);free(cabin.data);
    for(int i=0;i<5;i++)if(rescues[i])CGImageRelease(rescues[i]);
    if(sinkingHull)CGImageRelease(sinkingHull);
    if(dolphin)CGImageRelease(dolphin);
    for(int i=0;i<DockCount;i++)free(docks[i].image.data);
    if(harbourShip)CGImageRelease(harbourShip);
    if(eventFrame)CGImageRelease(eventFrame);
    if(helmFrame)CGImageRelease(helmFrame);
    if(consoleSource)CGImageRelease(consoleSource);
    if(consolePlate)CGImageRelease(consolePlate);
    for(int i=0;i<2;i++)if(timerFrames[i])CGImageRelease(timerFrames[i]);
    if(portImage)CGImageRelease(portImage);
    for(int i=0;i<PictureCount;i++)free(art[i].data);
}
- (const uint32_t *)pixels{return surface;}
- (NSUInteger)revision{return revision;}

- (BOOL)drawIntro:(Game *)g canvas:(Canvas *)layer {
    if(!art[8].data&&!signVisible)return NO;
    if(signVisible&&(!art[9].data||!art[34].data))return NO;
    if(signVisible){
        memcpy(surface,art[9].data,HDWidth*HDHeight*4);
        drawWater(surface,art[9].data,dockAge,9);
        // The quay spans rows 186..195. Align the visible brass foot,
        // not a transparent canvas margin, to the middle of those stones.
        int w=art[34].width*HDScale,h=art[34].height*HDScale;
        int ground=191*HDScale;
        // Land between the bollards and leave the warehouse name visible.
        int startX=(signX-50+136)*HDScale-w/2;
        int startY=ground-signFoot+MIN(0,signY)*HDScale;
        // Fade in as the cargo enters from above. Its penumbra contracts
        // over the quay, with a tighter contact shadow for the last 40 rows.
        CGFloat descent=MAX(0,MIN(1,1+signY/191.0));
        CGFloat fade=MIN(1,descent*4);
        CGFloat contact=MAX(0,1+MIN(0,signY)/40.0);
        CGFloat opacity=fade*fade*(3-2*fade)*(0.019+0.043*descent*descent+0.053*contact*contact);
        if(opacity>0){
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx,(startX+w*0.5)/HDScale,ground/(float)HDScale);
            CGContextSetRGBFillColor(ctx,0.05,0.02,0.01,opacity);
            for(int i=1;i<=16;i++){
                CGFloat spread=(1-descent)*i/16;
                CGFloat rx=53+i*0.85+spread*17,ry=0.4+i*0.19+spread*1.6;
                CGContextFillEllipseInRect(ctx,CGRectMake(-rx,-ry,2*rx,2*ry));
            }
            CGContextRestoreGState(ctx);
        }
        for(int y=MAX(0,startY);y<MIN(HDHeight,startY+h);y++){
            for(int x=MAX(0,startX);x<MIN(HDWidth,startX+w);x++){
                uint32_t c=art[34].data[(y-startY)*w+x-startX];
                if(c)surface[y*HDWidth+x]=over(c,surface[y*HDWidth+x]);
            }
        }
        // Only the two greeting lines are dynamic at the end of the sequence.
        memset(visibility,0,sizeof(visibility));
        for(int i=0;i<PixelCount;i++)visibility[layer->cells[i].label]++;
        return YES;
    }
    // The Amiga reveals both pictures in tiles. Use the same progress for a
    // continuous dissolve, without exposing either of the scratch bitmaps.
    int credits=0,dock=0;
    for(int i=0;i<PixelCount;i++){
        if(layer->cells[i].picture==9)credits++;
        if(layer->cells[i].picture==10)dock++;
    }
    if(!credits&&!dock)return NO;
    if(dock&&(!art[9].data||credits+dock<PixelCount/2))return NO;
    memset(visibility,0,sizeof(visibility));
    uint32_t *from=dock?art[8].data:NULL;
    uint32_t *to=dock?art[9].data:art[8].data;
    int amount=(dock?dock:credits)*256/PixelCount;
    if(amount==256){
        memcpy(surface,to,HDWidth*HDHeight*4);
    }else{
        uint32_t *target=surface;
        dispatch_apply(16,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(size_t stripe){
          size_t total=HDWidth*HDHeight;
          for(size_t i=total*stripe/16;i<total*(stripe+1)/16;i++){
            uint32_t a=from?from[i]:0,b=to[i];
            uint32_t rb=(((a&0xff00ff)*(256-amount)+(b&0xff00ff)*amount)>>8)&0xff00ff;
            uint32_t green=(((a&0xff00)*(256-amount)+(b&0xff00)*amount)>>8)&0xff00;
            target[i]=0xff000000|rb|green;
          }
        });
    }
    return YES;
}

// Compose only the sprites in this frame over a clean ocean.
- (void)drawSinking:(const SinkingFrame *)frame tick:(unsigned)tick {
    if(sinkingShip!=frame->ship){
        if(sinkingHull)CGImageRelease(sinkingHull);
        NSString *file=[NSString stringWithFormat:@"ships/%d.png",25+frame->ship];
        sinkingHull=tightImage(imageFile(folder,file));
        sinkingShip=frame->ship;
    }
    if(!dolphin)dolphin=tightImage(imageFile(folder,@"events/dolphin.png"));
    memcpy(surface,art[SinkingOcean].data,HDWidth*HDHeight*sizeof(*surface));
    CGContextSaveGState(ctx);
    if(sinkingHull)submergeHull(ctx,sinkingHull,frame->hull,tick);
    if(dolphin&&frame->podX<WIDTH)dolphinPod(ctx,dolphin,frame->podX,frame->podY);
    for(int i=0;i<frame->bubbleCount;i++)airBubble(ctx,frame->bubbles[i]);
    CGContextRestoreGState(ctx);
    CGContextFlush(ctx);
}

// The original bitmap contains opaque rectangles under the HD controls.
// Keep the original indices for selection and text detection, but sample
// the underlying illustration or canvas colour for rounded HD overlays.
- (void)prepareOverlays:(Game *)g canvas:(Canvas *)layer {
    Machine *m=&g->cpu;
    uint32_t bitmap=L(SCREEN+0x244);
    uint16_t coverage[MaxPanels+1]={0};
    memset(visibility,0,sizeof(visibility));
    memset(panelStyle,0,sizeof(panelStyle));
    memset(controlArea,0,sizeof(controlArea));

    int count=0;
    for(uint32_t p=L(WINDOW+62);p&&count++<96;p=L(p)){
        CGRect box=controlBounds(m,p);
        if(CGRectIsEmpty(box))continue;
        int kind=W(p+16)&7;
        // The Classic bevel extends one pixel outside the button hit box.
        if(kind==1)box=CGRectInset(box,-1,-1);
        else if(kind==3&&W(p+38)==2)box=speedPanel;
        else if(kind!=4)continue;
        box=CGRectIntersection(box,CGRectMake(0,0,WIDTH,HEIGHT));
        for(int y=box.origin.y;y<CGRectGetMaxY(box);y++)
            memset(controlArea+y*WIDTH+(int)box.origin.x,1,(size_t)box.size.width);
    }

    globeVisible=NO;
    for(int i=0;i<PixelCount;i++){
        Cell cell=layer->cells[i];
        if(!globeVisible&&cell.picture==GlobePicture+1){
            // The same scratch image is blitted centrally during setup and
            // against the left edge for the home port and ship views.
            globeCenter=CGPointMake(i%WIDTH-cell.uv%WIDTH+GlobeSize/2,
                                    i/WIDTH-cell.uv/WIDTH+GlobeSize/2);
            globeVisible=YES;
        }
        indices[i]=pixel(m,bitmap,i%WIDTH,i/WIDTH)&31;
        if(cell.panel&&!controlArea[i])coverage[cell.panel]++;
        if(cell.label&&cell.ink==indices[i])visibility[cell.label]++;
    }

    for(int i=1;i<=g->scene->panelCount;i++){
        Panel p=g->scene->panels[i-1];
        if(!coverage[i]||coverage[i]<p.w*p.h/5)continue;
        if(p.x==0&&p.y==0&&p.w==WIDTH&&p.h<=18){
            panelStyle[i]=PanelHeader;
            continue;
        }
        if(p.w<45||(p.w==WIDTH&&p.h>=HEIGHT-5))continue;
        int middle=(p.y+p.h/2)*WIDTH+p.x+p.w/2;
        int asset=layer->cells[middle].picture-1;
        // The flag scene has a single message with six bitmap text fragments.
        if(asset==18&&p.x==10&&p.y==40&&p.w==141&&p.h==141){
            panelStyle[i]=PanelPiracy;
            continue;
        }
        // The globe, sale, and mortgage pickers share this footer. If
        // only the return button exists there is no ship to select.
        uint32_t first=L(WINDOW+62);
        if(p.x==60&&p.y==185&&p.w==256&&p.h==15&&p.pen==2&&
           first&&!L(first)&&W(first+38)==1&&(W(first+8)==48||W(first+8)==33)){
            panelStyle[i]=PanelEmptyFleet;
            continue;
        }
        if(asset==5&&p.x==124&&p.y==188&&p.w==WIDTH-124&&p.h==12){
            panelStyle[i]=PanelOfficeStatus;
            continue;
        }
        if((asset==1&&p.h<20)||asset==6||asset==7||asset==12||asset==21||(asset==35&&p.h<20))continue;
        if(p.h<20&&p.y+p.h<HEIGHT&&(g->colors[p.pen&31]==0xf00||g->colors[p.pen&31]==0x00f))continue;
        CGRect box=CGRectMake(p.x,p.y,p.w,p.h);
        for(int j=1;j<=g->scene->labelCount;j++){
            if(!visibility[j])continue;
            Label *s=&g->scene->labels[j-1];
            if(CGRectContainsPoint(box,CGPointMake(s->x,s->y))){
                if(p.h>=20)panelStyle[i]=PanelDialog;
                else panelStyle[i]=g->colors[p.pen&31]==0xf50?PanelNotice:PanelStrip;
                break;
            }
        }
    }
}

- (void)paintBase:(Game *)g canvas:(Canvas *)canvas raw:(const uint32_t *)frame {
    [self prepareOverlays:g canvas:canvas];
    int event=canvas->cells[0].picture-1;
    if((event==10||event==16||event==20)&&art[event].data&&canvas->cells[PixelCount-1].picture==event+1){
        memcpy(surface,art[event].data,HDWidth*HDHeight*sizeof(*surface));
        drawWater(surface,art[event].data,g->frame,event);
        if(event==10)drawCastaway(ctx,canvas,rescues);
        if(event==20)stormRain(ctx,g->frame);
        return;
    }
    BOOL harbour=canvas->cells[50*WIDTH+50].picture==13;
    size_t bytes=HDWidth*HDHeight*sizeof(*surface);
    if(harbour&&!harbourBase)harbourBase=malloc(bytes);
    if(harbour&&harbourBase&&water.data){
        SeaMaterial material;
        uint32_t layout=seaLayout(&g->cpu,&material);
        if(layout!=seaKey){
            // The same backing store serves both harbours and offshore fields.
            memset(cachedTile,0,sizeof(cachedTile));
            seaKey=0;
            if(layout){
                SeaField field={.material=material};
                if(seaContours(&g->cpu,layout,&field)&&renderSeaField(harbourBase,water,&field))
                    seaKey=layout;
            }
        }
        if(seaKey){
            memcpy(surface,harbourBase,bytes);
            return;
        }
    }
    uint32_t palette[32];
    for(int i=0;i<32;i++){
        int v=g->colors[i];
        palette[i]=recolor(rgba(((v>>8)&15)*17,((v>>4)&15)*17,(v&15)*17));
    }
    BOOL rescue=harbour&&g->scene->manoeuvre.rescue;
    BOOL telex=isTelex(canvas),vesselPen[32]={0};
    for(int k=0;k<g->scene->vesselCount;k++)vesselPen[g->scene->vessels[k].pen&31]=YES;
    if(globeVisible&&
       (!globeReady||globeLatitude!=g->scene->latitude||globeLongitude!=g->scene->longitude)){
        globeLatitude=g->scene->latitude;globeLongitude=g->scene->longitude;
        renderGlobe(art[GlobePicture],globeAtlas,globeLongitude,globeLatitude);
        globeReady=art[GlobePicture].data&&globeAtlas.data;
    }
    for(int i=0;i<PixelCount;i++){
        Cell cell=canvas->cells[i];
        int x=i%WIDTH,y=i/WIDTH;
        int pen=indices[i];
        int id=cell.picture-1;
        // The game builds the assets column from strips of the crown.
        // Keep the original gold ramp instead of sampling HD crown jewels.
        if(office==OfficeRanking&&id==33&&x%80>=60)id=-1;
        source[i]=NULL;
        underlay[i]=NULL;
        if(telex&&id==36&&art[0].data){
            // Restore the clean bridge under the paper including its margins.
            source[i]=artPixel(art[0],x,y);
            stride[i]=HDWidth;
            continue;
        }
        int ink=pen;
        if(id==GlobePicture&&globeReady){
            // Restore the canvas beyond the rim and replace the old
            // rasterized leader with a single HD line above the globe.
            float dx=x+0.5f-globeCenter.x,dy=y+0.5f-globeCenter.y;
            if(dx*dx+dy*dy>(GlobeRadius+1)*(GlobeRadius+1)){
                fallback[i]=palette[0];
                continue;
            }
            ink=cell.original&31;
        }else if(controlArea[i]||panelStyle[cell.panel]!=PanelNone){
            ink=cell.original&31;
        }else if(cell.label&&cell.ink==pen){
            Label *s=&g->scene->labels[cell.label-1];
            // The Classic name and its offset shadow share the same pixels
            // after the foreground label has been recorded. Suppress both.
            if(id==12&&s->x+s->w>=WIDTH-6&&s->y<3&&(pen==21||pen==1)){
                ink=cell.paper;
            }else if(pen==s->color){
                // Localized captions can extend beyond the Classic button.
                BOOL onControl=(unsigned)s->x<WIDTH&&(unsigned)s->y<HEIGHT&&controlArea[s->y*WIDTH+s->x];
                ink=onControl?(cell.original&31):cell.paper;
            }
        }else if(id==0&&x>5&&x<248&&y>16&&y<146&&cell.original!=pen&&!cell.label){
            int red=frame[i]&255,green=(frame[i]>>8)&255;
            if((red<40&&green<40)||(red>220&&green<70))ink=cell.original;
            if(ink!=cell.original&&vesselPen[pen])ink=cell.original;
        }
        // Every HD path, including the globe and palette effects, reads
        // the clean background. Native text is drawn exactly once afterwards.
        unsigned v=g->colors[ink];
        background[i]=ink==pen?frame[i]:rgba(((v>>8)&15)*17,((v>>4)&15)*17,(v&15)*17);
        BOOL waterTile=id==12&&cell.uv%WIDTH>=198&&cell.uv%WIDTH<262&&cell.uv/WIDTH>=124&&cell.uv/WIDTH<156;
        // The game paints the ground, berth marker and ship over the sea
        // tile. Only the water and the moving hull need the water texture.
        BOOL sea=(ink>=8&&ink<=15)||(ink==5&&g->scene->manoeuvre.limit)||ink==2||ink==21||ink==1||ink==7;
        if(id==11&&art[10].data){
            source[i]=artPixel(art[10],x,y);
            stride[i]=HDWidth;
        }else if((rescue||(waterTile&&sea))&&water.data){
            source[i]=artPixel(water,x%64,y%32);
            stride[i]=water.width*HDScale;
        }else if(id==12&&quay.data&&(!waterTile||ink==30||ink==31)){
            source[i]=artPixel(quay,x%50,y%28);
            stride[i]=quay.width*HDScale;
            if(!waterTile&&dockIndex[cell.uv]){
                Piece part=docks[dockIndex[cell.uv]-1];
                uint32_t *detail=artPixel(part.image,cell.uv%WIDTH-part.x,cell.uv/WIDTH-part.y);
                if(detail){
                    underlay[i]=source[i];underStride[i]=stride[i];
                    source[i]=detail;stride[i]=part.image.width*HDScale;
                }
            }
        }else if(id>=0&&art[id].data&&(cell.original==ink||id==1||id==8||id==21||id==34||
                  (id==0&&y>=147))){
            source[i]=artPixel(art[id],cell.uv%WIDTH,cell.uv/WIDTH);
            stride[i]=art[id].width*HDScale;

        }
        if(!source[i]){
            uint32_t value=palette[ink];
            if(id==35)value=color(0x11283b);
            // The original sprite rectangle includes padding beyond the HD hull.
            if(shipMarket&&(id==-1||(id>=26&&id<=32)))value=color(paletteRGB(g->colors[0]));
            if(id==-1&&(v==0x452||v==0x337||v==0x00b))value=color(0x102436);
            if(id==9&&y>178&&x>30&&x<255){
                source[i]=artPixel(art[9],x,y);
                stride[i]=HDWidth;
            }
            if(id==0&&x>5&&x<248&&y>16&&y<146&&cell.original!=pen&&!cell.label){
                if((frame[i]&0xffffff)==0&&g->scene->harbourCount>0){
                    source[i]=artPixel(art[0],x,y);
                    stride[i]=HDWidth;
                }
            }
            if(id==1||id==7)value=shade(value,3);
            // Retain original chart colours, including the live history trace.
            if(office!=OfficeNone&&(id==-1||id==7))value=color(paletteRGB(v));
            if(id==12||id==11)value=shade(background[i],-6);
            if(waterTile&&(ink==30||ink==31))value=color(0x443d35);
            if(id==12&&v==0x0df)value=color(0x40f3ef);
            if(id==0&&x>5&&x<248&&y>16&&y<146)value=background[i];
            fallback[i]=value;
        }
    }
    // Each manoeuvre advances at 50 Hz. Reuse the already composited
    // tiles of the fixed quay and water. The berth, boat and gauges
    // remain live. A tile's backing texture is fixed by its screen x/y.
    uint32_t *base=harbour&&harbourBase?harbourBase:surface;
    for(int y=0;y<HEIGHT;y++)for(int x=0;x<WIDTH;x++){
        int i=y*WIDTH+x;
        uint32_t *dst=base+(y*HDWidth+x)*HDScale;
        uint32_t *src=source[i];
        if(base!=surface){
            if(src&&cachedTile[i]==src)continue;
            cachedTile[i]=canvas->cells[i].picture==13?src:NULL;
        }
        if(src){
            int id=canvas->cells[i].picture-1;
            if(underlay[i]){
                for(int k=0;k<HDScale;k++)for(int j=0;j<HDScale;j++)
                    dst[k*HDWidth+j]=over(src[k*stride[i]+j],underlay[i][k*underStride[i]+j]);
            }else if(id>=26&&id<=34){
                unsigned paper=(shipMarket||office==OfficeRanking)?paletteRGB(g->colors[0]):0x10263a;
                uint32_t base=shade(color(paper),((x*23+y*19+x*y*11)&7)-3);
                for(int k=0;k<HDScale;k++)for(int j=0;j<HDScale;j++)
                    dst[k*HDWidth+j]=over(src[k*stride[i]+j],base);
            }else{
                for(int k=0;k<HDScale;k++)memcpy(dst+k*HDWidth,src+k*stride[i],HDScale*4);
            }
        }else{
            uint32_t c=fallback[i];
            int noise=((x*23+y*19+x*y*11)&7)-3;
            uint32_t top=y&&!source[i-WIDTH]?fallback[i-WIDTH]:c;
            uint32_t left=x&&!source[i-1]?fallback[i-1]:c;
            uint32_t right=x+1<WIDTH&&!source[i+1]?fallback[i+1]:c;
            uint32_t bottom=y+1<HEIGHT&&!source[i+WIDTH]?fallback[i+WIDTH]:c;
            for(int k=0;k<HDScale;k++)for(int j=0;j<HDScale;j++){
                uint32_t v=c;
                // Round the corners of procedural lines and sprites along their diagonals.
                if(top!=bottom&&left!=right){
                    if(j+k<HDScale/3&&left==top)v=left;
                    if(j-k>HDScale*2/3-1&&right==top)v=right;
                    if(k-j>HDScale*2/3-1&&left==bottom)v=left;
                    if(j+k>HDScale*5/3-2&&right==bottom)v=right;
                }
                dst[k*HDWidth+j]=shade(v,noise);
            }
        }
    }
    if(base!=surface)memcpy(surface,base,bytes);
}

- (void)bridge:(Game *)g canvas:(Canvas *)canvas frame:(const uint32_t *)frame {
    BOOL running=(frame[168*WIDTH+19]&255)>128;
    int weekday=0;
    for(int k=0;k<7;k++){
        if((frame[167*WIDTH+138+15*k]&255)<60)weekday=k;
    }
    NSInteger weeks=0,years=0;
    for(int i=1;i<=g->scene->labelCount;i++){
        if(!visibility[i])continue;
        Label *label=&g->scene->labels[i-1];
        if(label->y<181||label->x<140||label->x>224)continue;
        NSInteger value=MAX(0,atoi(label->text));
        if(label->x<180)weeks=value;
        else years=value;
    }
    int state=weekday|(running<<3)|((weeks==1)<<4)|((years==1)<<5);
    if(!consolePlate||state!=consoleState){
        if(!consoleSource)consoleSource=imageFile(folder,@"bridge/console.jpg");
        if(consolePlate)CGImageRelease(consolePlate);
        consolePlate=newConsole(ctx,consoleSource,running,weekday,isGerman,weeks==1,years==1);
        consoleState=state;
    }
    CGContextSaveGState(ctx);
    CGContextConcatCTM(ctx,consoleTransform());
    CGContextClipToRect(ctx,consoleCrop);
    if(consolePlate){
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx,0,CGImageGetHeight(consolePlate));
        CGContextScaleCTM(ctx,1,-1);
        CGContextDrawImage(ctx,CGRectMake(0,0,CGImageGetWidth(consolePlate),CGImageGetHeight(consolePlate)),consolePlate);
        CGContextRestoreGState(ctx);
    }
    chronometer(ctx,dayStep);
    counter(ctx,weeks,1926);
    counter(ctx,years,2716);
    playerBars(ctx,indices,g->colors);
    CGContextRestoreGState(ctx);
    // Match the symbols to the resized map without moving the game controls.
    CGContextSaveGState(ctx);
    clipMap(ctx,bridgeMap);
    CGContextTranslateCTM(ctx,bridgeMap.origin.x,bridgeMap.origin.y);
    CGContextScaleCTM(ctx,bridgeMap.size.width/mapCoordinates.size.width,
                          bridgeMap.size.height/mapCoordinates.size.height);
    CGContextTranslateCTM(ctx,-mapCoordinates.origin.x,-mapCoordinates.origin.y);
    drawFleet(ctx,g,canvas,art[0]);
    CGContextRestoreGState(ctx);
}

- (void)captain:(Game *)g {
    wallPlates(ctx);
    // The old picture number and source coordinates identify the port.
    // Each port has its own full-resolution image.
    Machine *m=&g->cpu;
    Cell c=canvas(g,L(SCREEN+0x244))->cells[50*WIDTH+225];
    int pic=c.picture-1;
    int slot=(2-(c.uv/WIDTH)/67)*3+(c.uv%WIDTH)/93;
    int port=pic==13?(slot==8?10:1+slot):pic==14?11+slot:pic==15?20+slot:9;
    if(port!=currentPort){
        if(portImage)CGImageRelease(portImage);
        portImage=imageFile(folder,[NSString stringWithFormat:@"ports/%d.jpg",port]);
        currentPort=port;
    }
    porthole(ctx,portImage);
    chalkboard(ctx);
    clipboard(ctx,g);
}

- (void)lift:(Game *)g {
    // The original door uses a different footprint. Restore the entire
    // illustration, then move the two brass halves behind the door frame.
    if(!art[6].data)return;
    memcpy(surface,art[6].data,HDWidth*HDHeight*4);
    if(cabin.data)for(int y=0;y<54*HDScale;y++)
        memcpy(surface+(96*HDScale+y)*HDWidth+135*HDScale,cabin.data+y*50*HDScale,50*HDScale*4);
    for(int i=0;i<2;i++){
        int dx=(int)round(g->scene->liftOpening*25.0*HDScale/23.0)*(i?1:-1);
        int start=(135+25*i)*HDScale;
        for(int y=96*HDScale;y<150*HDScale;y++){
            int left=MAX(135*HDScale,start+dx);
            int right=MIN(185*HDScale,start+dx+25*HDScale);
            if(left>=right)continue;
            int dest=y*HDWidth+left;
            memcpy(surface+dest,art[6].data+dest-dx,(right-left)*4);
        }
        if(g->scene->liftOpening>0&&g->scene->liftOpening<23){
            fill(ctx,0xe1b771);
            CGContextFillRect(ctx,CGRectMake(160+dx/(float)HDScale-(i?0:0.5),96,0.5,54));
        }
    }
    rounded(ctx,CGRectMake(139,87.6,42,6.1),0.7,0x563515,0xb38344);
    int floor=g->scene->liftFloor;
    for(int i=0;i<7;i++){
        float x=142.8+5.8*i;
        CGRect light=CGRectMake(x-2,88.8,4,4);
        rounded(ctx,light,0.7,i==6-floor?0xf9ba44:0x211710,0xba8745);
        if(i==6-floor){
            fill(ctx,0xfff5cc);CGContextFillEllipseInRect(ctx,CGRectInset(light,1.15,1.15));
        }
    }
}
- (void)drawGlobe:(Scene *)scene {
    CGRect rim=CGRectMake(globeCenter.x-GlobeRadius,globeCenter.y-GlobeRadius,2*GlobeRadius,2*GlobeRadius);
    stroke(ctx,0xa26b2b,1.3);
    CGContextStrokeEllipseInRect(ctx,rim);
    stroke(ctx,0xf9cf86,0.45);
    CGContextStrokeEllipseInRect(ctx,rim);

    GlobeMarker marker=scene->globeMarker;
    if(!marker.labelX)return;
    CGPoint point=globeMarkerPoint(globeCenter,scene);
    CGPoint line[]={point,CGPointMake(marker.labelX,marker.labelY)};
    CGContextSaveGState(ctx);
    CGContextSetLineCap(ctx,kCGLineCapRound);
    stroke(ctx,0x151d27,1.25);
    CGContextStrokeLineSegments(ctx,line,2);
    stroke(ctx,0xffdb8a,0.58);
    CGContextStrokeLineSegments(ctx,line,2);
    CGRect pin=CGRectMake(point.x-2.8,point.y-2.8,5.6,5.6);
    fill(ctx,0xad3022);
    CGContextFillEllipseInRect(ctx,pin);
    stroke(ctx,0x0b1621,0.85);
    CGContextStrokeEllipseInRect(ctx,pin);
    stroke(ctx,0xffdf96,0.58);
    CGContextStrokeEllipseInRect(ctx,CGRectInset(pin,0.35,0.35));
    fill(ctx,0xfff2d5);
    CGContextFillEllipseInRect(ctx,CGRectInset(pin,1.9,1.9));
    CGContextRestoreGState(ctx);
}

- (void)drawPanels:(Game *)g canvas:(Canvas *)layer {
    for(int i=1;i<=g->scene->panelCount;i++){
        if(!panelStyle[i])continue;
        Panel p=g->scene->panels[i-1];
        CGRect box=CGRectMake(p.x,p.y,p.w,p.h);
        // Once the contract has closed, its readouts are still present
        // in the old bitmap until the player dismisses the receipt.
        if(marketNotice&&(p.pen==14||p.y==185))continue;
        if(panelStyle[i]==PanelHeader){
            statusHeader(ctx,box,g->colors[p.pen&31]);
        }else if(shipMarket&&panelStyle[i]==PanelDialog&&(p.pen==14||p.pen==3)){
            tintedPanel(ctx,box,g->colors[p.pen]);
        }else if(office==OfficeRanking&&p.pen==2&&p.x==140&&p.y==160&&p.h==40){
            tintedPanel(ctx,box,g->colors[p.pen]);
            // Colour keys have no text. Restore these child fills after
            // drawing their common background, using the live palette.
            for(int row=0;row<2;row++){
                int child=layer->cells[(p.y+10+row*20)*WIDTH+p.x+98].panel;
                if(!child||child==i)continue;
                Panel key=g->scene->panels[child-1];
                if(key.w!=36||key.h!=16)continue;
                CGRect swatch=CGRectInset(CGRectMake(key.x,key.y,key.w,key.h),1.2,1.3);
                rounded(ctx,swatch,1,paletteRGB(g->colors[key.pen&31]),0xfff3d9);
            }
        }else if(panelStyle[i]==PanelEmptyFleet){
            unsigned ink=office==OfficePositions?0x192316:0xfff3d9;
            words(ctx,g->german?@"Ihre Flotte ist noch leer.":@"No ships in your fleet",
                  CGRectMake(20,77,280,22),13,ink,YES);
            words(ctx,g->german?@"Beim Schiffsmakler können Sie ein Schiff kaufen.":@"You can buy a ship from the broker.",
                  CGRectMake(20,102,280,17),9.6,ink,YES);
        }else if(office==OfficePositions&&panelStyle[i]==PanelStrip){
            tintedPanel(ctx,CGRectInset(box,0,0.65),g->colors[p.pen&31]);
        }else if(office==OfficeAccounts&&(p.pen==2||p.pen==3||p.pen==4||p.pen==16)){
            // Centre the passive surround on the original clickable controls.
            if(p.x==65&&p.y==28)box=CGRectMake(63,p.y,194,p.h);
            if(p.x==55&&p.y==28)box=CGRectMake(71,p.y,178,p.h);
            if(p.x==100&&p.y==40)box=CGRectMake(100,p.y,127,p.h);
            tintedPanel(ctx,box,g->colors[p.pen]);
            if(p.pen==2)ledgerRules(ctx,p);
        }else if(panelStyle[i]==PanelPiracy){
            // Keep the bottom edge and the original OK gadget in place.
            box.origin.y=CGRectGetMaxY(box)-88;
            box.size.height=88;
            panelFrame(ctx,box,YES);
            CGFloat x=box.origin.x+9,y=box.origin.y,w=box.size.width-18;
            rowText(ctx,g->german?@"Piratenüberfall":@"Pirate attack",
                    CGRectMake(x,y+6,w,16),11.8,0xffd18a,YES,NO);
            stroke(ctx,0xba8455,0.34);
            lineSegment(ctx,x,y+26,x+w,y+26);
            rowText(ctx,g->german?@"Die Crew blieb unverletzt.":@"The crew was unharmed.",
                    CGRectMake(x,y+31,w,14),9.2,0xfff3dd,NO,NO);
            rowText(ctx,g->german?@"Die Ladung wurde gestohlen.":@"The cargo was stolen.",
                    CGRectMake(x,y+46,w,14),9.2,0xfff3dd,NO,NO);
        }else if(panelStyle[i]==PanelOfficeStatus){
            button(ctx,officeStatusRect(p),0x20435b,0xc69b56);
        }else if(panelStyle[i]==PanelNotice){
            box=CGRectInset(noticeRect(p),0.22,0.22);
            rounded(ctx,box,1.4,0xce4100,0xffba70);
            enamel(ctx,CGRectInset(box,0.28,0.28),1.12,0xff6611,0xe44900);
        }else if(panelStyle[i]==PanelStrip){
            if(broker==BrokerFloors&&p.x==80){
                CGRect row=floorButton((p.y-55)/FloorPitch);
                BOOL down=g->pressed&&word(&g->cpu,g->pressed+6)==p.y+1;
                floorFace(ctx,CGRectMake(p.x,row.origin.y,p.w,row.size.height),NO,down);
                continue;
            }
            if((broker==BrokerOffers&&p.x==30)||(broker==BrokerHighTech&&p.x==230)){
                if(broker==BrokerOffers)box.origin.y+=2;
                tintedPanel(ctx,box,g->colors[p.pen&31]);
                continue;
            }
            rounded(ctx,box,1.3,0x0c2437,0xb38a51);
            enamel(ctx,CGRectInset(box,0.3,0.3),1,0x20435b,0x0e2436);
        }else{
            if(p.h<64&&p.y>4&&p.y+p.h<HEIGHT-4)box=CGRectInset(box,-2,-2);
            if(p.y+p.h==HEIGHT)box.size.height-=1;
            if(broker==BrokerFloors&&p.x==30&&p.y==50)floorPlate(ctx,floorPanel());
            else if(eventTick){
                // Reuse the expensive blurred bezel while the waves move.
                BOOL alert=g->colors[p.pen&31]==0xf00;
                if(eventFrame&&(alert!=eventAlert||!CGRectEqualToRect(box,eventBox))){
                    CGImageRelease(eventFrame);eventFrame=NULL;
                }
                eventBox=box;eventAlert=alert;
                instrumentFrame(ctx,box,&eventFrame,alert);
                if(alert&&layer->cells[0].picture==21)stormRim(ctx,box,g);
            }else panelFrame(ctx,box,g->colors[p.pen&31]==0xf00);
        }
    }
}
- (void)harbour:(Game *)g {
    Scene *scene=g->scene;
    Manoeuvre pose=scene->manoeuvre;
    if(pose.rescue)drawLifeRaft(ctx,pose);
    else if(pose.limit)drawManoeuvreGoal(ctx,&g->cpu);
    if(pose.bow>pose.stern&&harbourShip){
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx,pose.x+0.5,pose.y+0.5);
        CGContextRotateCTM(ctx,pose.heading*M_PI/180.);
        CGContextScaleCTM(ctx,1,-1);
        CGContextSetShadow(ctx,CGSizeMake(0.35,-0.65),1);
        CGContextDrawImage(ctx,CGRectMake(pose.stern,-3.5,pose.bow-pose.stern,7),harbourShip);
        CGContextRestoreGState(ctx);
    }
    drawHourglass(ctx,pose,timerFrames);
    instrumentFrame(ctx,CGRectMake(275,75,44.5,124.5),&helmFrame,NO);
    words(ctx,g->german?@"VOR":@"FWD",CGRectMake(277,78,40,12),8.5,0xffe4ad,YES);
    words(ctx,g->german?@"ZUR.":@"REV",CGRectMake(277,89,40,10),7,0xd6e6e6,YES);
    lever(ctx,CGRectMake(292,104,11,82),MAX(105,MIN(185,scene->throttle)));
    fill(ctx,0x68ece0);
    CGContextFillRect(ctx,CGRectMake(307,MAX(105,MIN(185,scene->speed)),5,0.9));
    rounded(ctx,CGRectMake(281,187,32,10),1.5,0x07121b,0xcb9859);
    fill(ctx,0x9db4be);
    CGContextFillRect(ctx,CGRectMake(283,191.5,28,1));
    button(ctx,CGRectMake(MAX(282,MIN(312,scene->rudder))-2.3,188,4.6,8),0xb78337,0xffdca4);
}
- (void)controls:(Game *)g captain:(BOOL)captain {
    Machine *m=&g->cpu;
    int count=0;
    for(uint32_t p=L(WINDOW+62);p&&count++<96;p=L(p)){
        CGRect box=controlBounds(m,p);
        if(CGRectIsEmpty(box))continue;
        int x=box.origin.x,y=box.origin.y,w=box.size.width,h=box.size.height;
        if(captain&&x==41&&w==69&&y>=134&&y<=182)continue;
        int kind=W(p+16)&7;
        if(kind==1){
            if(broker==BrokerFloors&&x==51){
                floorFace(ctx,brokerControl(broker,box),YES,g->pressed==p);
                continue;
            }
            int index=indices[(y+h/2)*WIDTH+x+1];
            unsigned c=g->colors[index];
            BOOL chosen=(c>>8)>10&&(c&0xf0)<0x80;
            if(x>0)chosen|=g->colors[indices[(y+h/2)*WIDTH+x-1]]==0xf00;
            unsigned face=chosen?0x9d3027:0x164264;
            if((shipMarket||office!=OfficeNone)&&!chosen)face=0x183eaf;
            if(g->pressed==p)face=0x085b60;
            if(W(p+12)&0x100)face=0x19232a;
            if(isFuelButton(box)){
                box=fuelButton(box);
                face=g->pressed==p?0x085b60:0x183eaf;
            }
            if(W(p+38)==300)box=stormChoice(m,canvas(g,L(SCREEN+0x244)),p,box);
            button(ctx,box,face,chosen?0xffbe61:0xc69b56);
            if(!L(L(p+26)+12)&&w<16&&h<16){
                rounded(ctx,CGRectInset(box,2,2),1,0x0a1f2e,0xffcf81);
                if(W(p+12)&0x80){
                    fill(ctx,0x4fe9c0);CGContextFillRect(ctx,CGRectInset(box,4,4));
                }
            }
        }else if(kind==3&&W(p+38)==2){
            int thumb=W(L(p+18)+6);
            if(thumb<3||thumb>=h)thumb=5;
            float offset=(h-thumb)*W(L(p+34)+4)/65535.0f;
            panelFrame(ctx,speedPanel,NO);
            lever(ctx,CGRectMake(x+4,y,w-8,h),y+offset+thumb*0.5);
        }else if(kind==4){
            BOOL selected=g->active==p;
            // Keep the bevel inside the parent even when the Amiga
            // string gadget extends past the dialog edge.
            for(int i=1;i<=g->scene->panelCount;i++)if(panelStyle[i]==PanelDialog){
                Panel panel=g->scene->panels[i-1];
                CGRect frame=CGRectMake(panel.x,panel.y,panel.w,panel.h);
                if(CGRectContainsPoint(frame,box.origin)&&CGRectGetMaxX(box)>CGRectGetMaxX(frame)-3)
                    box.size.width=MAX(10,CGRectGetMaxX(frame)-3-x);
            }
            rounded(ctx,box,1.3,shipMarket?0x05387a:0x051621,selected?0x69ede6:0xe4b368);
            uint32_t si=L(p+34);
            NSString *value=[NSString stringWithCString:str(L(si)) encoding:NSISOLatin1StringEncoding];
            BOOL replace=selected&&g->replaceNumber;
            if(replace){
                fill(ctx,0x14637d);
                CGContextFillRect(ctx,CGRectInset(box,1.3,1.3));
            }
            drawTextLine(ctx,value?:@"",CGRectInset(box,3,0),MIN(8.5,h*0.66),0xffefcf,NO,selected&&!replace?W(si+8):-2,NO);
        }
    }
}

- (void)labels:(Game *)g canvas:(Canvas *)canvas bridge:(BOOL)bridge {
    Machine *m=&g->cpu;
    BOOL telex=bridge&&isTelex(canvas);
    if(telex)telexLines(ctx,g->scene,visibility);
    int noticePanel=formattedNotice(ctx,g,canvas,panelStyle,visibility);
    BOOL hasShadow[MaxLabels+1]={0};
    for(int i=1;i<=g->scene->labelCount;i++){
        Label *s=g->scene->labels+i-1;
        if(!visibility[i]||s->x<0||s->y<0||s->x>=WIDTH||s->y>=HEIGHT)continue;
        int owner=canvas->cells[s->y*WIDTH+s->x].panel;
        if(panelStyle[owner]==PanelEmptyFleet||panelStyle[owner]==PanelPiracy||(noticePanel&&owner==noticePanel))continue;
        if(marketNotice&&owner&&(g->scene->panels[owner-1].pen==14||g->scene->panels[owner-1].y==185))continue;
        if(bridge&&s->y>=180)continue;
        if(telex&&s->y>=54&&s->y<144&&s->h==8)continue;
        if(visibility[i]<s->w*s->h&&coveredByDialog(canvas,panelStyle,i,s))continue;
        // Convert the thin surviving edge of a Classic shadow to one
        // native shadow behind the foreground glyphs.
        BOOL shadow=NO;
        for(int j=i+1;j<=g->scene->labelCount;j++){
            if(!visibility[j])continue;
            Label *front=&g->scene->labels[j-1];
            if(abs(s->x-front->x)<=1&&abs(s->y-front->y)<=1&&!strcmp(s->text,front->text)){
                if(s->x!=front->x||s->y!=front->y)hasShadow[j]=YES;
                shadow=YES;
                break;
            }
        }
        if(shadow||visibility[i]<s->w*s->h/3)continue;
        NSString *v=[NSString stringWithCString:s->text encoding:NSISOLatin1StringEncoding];
        v=[v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if(!v.length)continue;
        if(canvas->cells[s->y*WIDTH+s->x].picture==22&&CGRectContainsPoint(radarCourse,CGPointMake(s->x,s->y))){
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx,CGRectGetMidX(radarCourse),0);
            CGContextScaleCTM(ctx,1.32,1);
            words(ctx,v,CGRectMake(-28,130,56,12),10.6,0xf5f7ef,YES);
            CGContextRestoreGState(ctx);
            continue;
        }
        if([v isEqualToString:@"ok"])v=@"OK";
        if(!unicodeGame()&&s->h==13&&(office==OfficeAccounts||panelStyle[owner]==PanelDialog||(L(WINDOW+62)&&W(L(WINDOW+62)+38)==301))){
            if([v isEqualToString:@"ja"])v=@"Ja";
            if([v isEqualToString:@"nein"])v=@"Nein";
            if([v isEqualToString:@"yes"])v=@"Yes";
            if([v isEqualToString:@"no"])v=@"No";
            if([v isEqualToString:@"Please choose and action:"])v=@"Choose an action";
            if([v isEqualToString:@"Wieviel?"])v=@"Wie viel?";
            if([v isEqualToString:@"Ein/Ausgaben"])v=@"Ein- und Ausgaben";
            if([v isEqualToString:@"löschen"])v=@"Löschen";
            if([v isEqualToString:@"GUV"])v=@"Gewinn und Verlust";
            if([v isEqualToString:@"Vermögen Gesamt:"])v=@"Gesamtvermögen:";
            if([v isEqualToString:@"Ausgaben Zinsen:"])v=@"Zinsaufwand:";
            if([v isEqualToString:@"Ausgaben allgemein:"])v=@"Allgemeine Ausgaben:";
            if([v isEqualToString:@"Info Schiffe; Tonnage:"])v=@"Flotte und Tonnage";
            if([v isEqualToString:@"Ship information; Tonnage:"])v=@"Fleet and tonnage";
            if([v isEqualToString:@"of whom:"])v=@"Breakdown";
        }
        if(panelStyle[owner]==PanelDialog){
            Panel panel=g->scene->panels[owner-1];
            // Setup prompts have their own frames, separate from the choices.
            if(panel.x==60&&panel.w==201&&panel.pen==8){
                BOOL de=g->german;
                if(panel.y==40&&panel.h==41){
                    BOOL duration=!strcmp(s->text,str(localized(g,0x10116)));
                    BOOL difficulty=!strcmp(s->text,str(localized(g,0x10162)));
                    if(duration||difficulty){
                        NSString *prompt=duration?(de?@"Spieldauer wählen":@"Choose the game duration"):
                                                  (de?@"Schwierigkeitsgrad wählen":@"Choose a difficulty level");
                        words(ctx,prompt,CGRectMake(68,40,185,41),11.5,0xffe6ae,YES);
                        continue;
                    }
                    if(!strcmp(s->text,str(localized(g,0x1012f)))||!strcmp(s->text,str(localized(g,0x1017a))))continue;
                }
                if(panel.y==40&&panel.h==61){
                    if(s->y==46){
                        words(ctx,de?@"Wie viele Spieler?":@"How many players?",CGRectMake(68,51,185,20),11.5,0xffe6ae,YES);
                        words(ctx,de?@"Jeder Spieler führt eine Reederei.":@"Each player runs a shipping company.",CGRectMake(68,72,185,15),9.3,0xfff6df,YES);
                    }
                    continue;
                }
                if(panel.y==120&&panel.h==31){
                    if(s->y==121)words(ctx,de?@"Spieler":@"Players",CGRectMake(67,120,59,31),9.4,0xfff6df,YES);
                    continue;
                }
                if(panel.y==35&&panel.h==62){
                    if(s->y==46)words(ctx,v,CGRectMake(68,44,185,20),11.4,0xffe6ae,YES);
                    if(s->y==61)words(ctx,de?@"Geben Sie Ihren Namen und die Firma an.":@"Enter your name and company.",CGRectMake(68,66,185,19),9,0xfff6df,YES);
                    continue;
                }
            }
        }
        CGRect rect=CGRectMake(s->x,s->y,MIN(WIDTH-s->x,s->w),s->h);
        BOOL center=NO;
        unsigned ink=0xffefcf;
        if(shipMarket)ink=0xffffff;
        if(s->h==7&&canvas->cells[110*WIDTH+140].picture==36){
            BOOL paper=s->x<138;
            if([v hasPrefix:@"---"]){
                CGContextSaveGState(ctx);
                stroke(ctx,0xe2dfca,0.42);
                CGContextSetLineDash(ctx,0,(CGFloat[]){2.8,1.3},2);
                lineSegment(ctx,163,s->y+3.5,303,s->y+3.5);
                CGContextRestoreGState(ctx);
            }else{
                if(paper&&s->y==61&&g->scene->company&&[v hasPrefix:@"$"])v=companyCash(g);
                rect.size.width=(paper?128:308)-rect.origin.x;
                words(ctx,v,rect,paper?6.65:6.55,paper?0x14191c:0xf1efdc,NO);
            }
            continue;
        }
        if(s->h==7&&s->x==163)ink=0xeed6aa;
        if(s->y<=13&&s->x<8)ink=0xfff3d9;
        if([v hasPrefix:@"---"]) {
            stroke(ctx,0xc39659,0.32);
            CGContextMoveToPoint(ctx,s->x,s->y+3.5);CGContextAddLineToPoint(ctx,s->x+s->w,s->y+3.5);
            CGContextStrokePath(ctx);
            continue;
        }
        int count=0;
        BOOL field=NO;
        for(uint32_t p=L(WINDOW+62);p&&count++<96;p=L(p)){
            int x=sx(p+4),y=sx(p+6),w=W(p+8),h=W(p+10);
            // Classic puts some units inside the unused end of a
            // string gadget ("days", for instance). Reserve a gap so
            // the HD border never runs through the unit.
            if((W(p+16)&7)==4&&abs(s->y-y)<=1&&s->x>=x+w/2&&s->x<x+w+3&&x+w+4+s->w<=WIDTH){
                rect.origin.x=x+w+4;
                rect.origin.y=y;
                rect.size.height=h;
                break;
            }
            if(s->x<x||s->x>x+6||s->y<y||s->y>y+3)continue;
            field=(W(p+16)&7)==4&&s->x==x+3&&s->y==y+2;
            if((W(p+16)&7)==1){
                center=YES;
                CGRect bounds=stormChoice(m,canvas,p,CGRectMake(x,y,w,h));
                rect=CGRectInset(brokerControl(broker,bounds),1.25,0);
            }
            break;
        }
        if(field)continue; // Already drawn together with the field's caret.
        if(!center&&s->x==174&&canvas->cells[114*WIDTH+124].picture==2&&
           (s->y==60||s->y==74||s->y==102)){
            CGRect box=fuelReadout(s->y==60?0:s->y==74?1:2);
            words(ctx,v,CGRectInset(box,3,0),9.35,0xfff5dc,NO);
            continue;
        }
        if(canvas->cells[0].picture==21&&s->y>=15&&s->color==1){
            if(panelStyle[owner]==PanelDialog){
                Panel p=g->scene->panels[owner-1];
                BOOL headline=s->y==p.y+5;
                if(headline&&!strcmp(s->text,str(localized(g,0x1eacc))))v=g->german?@"Sturmwarnung":@"Storm warning";
                if(!strcmp(s->text,str(localized(g,0x1ead8))))v=g->german?@"Auf Ihrer Route zieht ein Sturm auf.":@"A storm lies ahead.";
                if(!g->german&&[v isEqualToString:@"has suffered damaged."])v=@"has suffered damage.";
                if(!g->german&&!unicodeGame()){
                    if([v hasPrefix:@"time to round: "])v=[@"Detour: " stringByAppendingString:[v substringFromIndex:@"time to round: ".length]];
                    if([v hasPrefix:@"state: "])v=[@"Condition: " stringByAppendingString:[v substringFromIndex:@"state: ".length]];
                }
                rect.size.width=p.x+p.w-s->x-10;
                rowText(ctx,v,rect,headline?10.8:9.8,stormInk(g),headline,NO);
                continue;
            }
            if(center){
                ink=stormInk(g);
                if(!g->german&&!unicodeGame()){
                    if([v isEqualToString:@"round"])v=@"Go around";
                    if([v isEqualToString:@"pass through"])v=@"Sail through";
                }
            }
        }
        if(center&&[languageCode() isEqualToString:@"el"]&&[v.lowercaseString isEqualToString:@"info"])
            v=@"Πληρ.";
        if(broker!=BrokerNone){
            BOOL caption=broker==BrokerFloors&&s->x==85&&s->y>=57;
            BOOL price=(broker==BrokerOffers&&s->x==33)||(broker==BrokerHighTech&&s->x==233);
            if(caption){
                if(unicodeGame())rect.size.width=185;
                CGRect row=floorButton((s->y-57)/FloorPitch);
                rect.origin.y=row.origin.y;
                rect.size.height=row.size.height;
            }else if(price&&broker==BrokerHighTech)rect.origin.y-=2;
            if(center||caption||price){
                CGContextSaveGState(ctx);
                if(shipMarket||broker==BrokerFloors){
                    castShadow(ctx,0.32,0.52,0.5,0.65);
                    ink=0xffffff;
                }
                drawTextLine(ctx,v,rect,broker==BrokerFloors?10:9,ink,center,kCFNotFound,YES);
                CGContextRestoreGState(ctx);
                continue;
            }
        }
        if(canvas->cells[50*WIDTH+50].picture==13&&s->x+s->w>=WIDTH-6&&s->y<3){
            center=YES;
            // Only draw the plaque for a real name, above berths at y=11.
            rounded(ctx,CGRectMake(257,0.5,62,9.5),1.5,0x102637,0xe4b062);
            rect=CGRectMake(258,0.5,60,9.5);
        }
        if(signVisible&&s->y<20){
            if(s->y<8)panelFrame(ctx,CGRectMake(48,0.5,224,20.5),NO);
            rect=CGRectMake(52,s->y,216,8);
            CGContextSaveGState(ctx);
            if(hasShadow[i])castShadow(ctx,0.6,0.7,0.58,0.76);
            words(ctx,v,rect,7.1,0xffefcf,YES);
            CGContextRestoreGState(ctx);
            continue;
        }
        // Use the actual field, not the low Classic text origin, to
        // centre the ink. Keep free-standing paragraph lines independent.
        if(!center){
            if(panelStyle[owner]==PanelDialog){
                Panel p=g->scene->panels[owner-1];
                if(p.x==10&&p.y==90&&s->x==31&&(s->y==101||s->y==116)){
                    rowText(ctx,v,CGRectMake(31,s->y,101,13),9.8,ink,s->y==101,NO);
                    continue;
                }
                if(p.x==120&&p.y==28&&s->x==124){
                    // The repair prompt used to run into the bottom bevel.
                    if(!unicodeGame()&&s->y>=113){
                        if(s->y==113)rowText(ctx,g->german?@"Reparaturumfang":@"Repair by",
                            CGRectMake(128,113,98,13),9.4,ink,YES,NO);
                        continue;
                    }
                    if(g->german&&s->y==61&&[v hasPrefix:@"Kosten: $ "]){
                        NSString *amount=[v componentsSeparatedByString:@" "][2];
                        v=[NSString stringWithFormat:@"Pro Prozentpunkt: %@",ledgerAmount([@"$ " stringByAppendingString:amount],YES)];
                    }
                    if(g->german&&s->y==76&&[v hasPrefix:@"Maximal: $ "])
                        v=[@"Vollreparatur: " stringByAppendingString:ledgerAmount([v substringFromIndex:9],YES)];
                    rect=CGRectMake(128,s->y<=76?s->y+4:s->y-4,s->y<=76?174:97,13);
                    rowText(ctx,v,rect,9.3,ink,s->y==31,NO);
                    continue;
                }
                if(p.x==60&&p.y==38&&s->x==81){
                    // The status-dependent percentage sets the borrowing
                    // limit against net worth. Interest has its own row.
                    if(!unicodeGame()){
                        NSString *prefix=g->german?@"Maximal: $":@"Maximum: $";
                        if([v hasPrefix:prefix]){
                            NSString *amount=[@"$ " stringByAppendingString:[v substringFromIndex:prefix.length]];
                            v=[(g->german?@"Maximal: ":@"Maximum: ") stringByAppendingString:ledgerAmount(amount,g->german)];
                        }
                        if([v hasSuffix:@" % vom Vermögen"]||[v hasSuffix:@"% o.p."]){
                            int share=[[v stringByReplacingOccurrencesOfString:@"with " withString:@""] intValue];
                            v=[NSString stringWithFormat:g->german?@"%d %% des Nettovermögens":@"%d%% of net worth",share];
                        }
                        if([v hasPrefix:@"interest:"])v=[v stringByReplacingOccurrencesOfString:@"interest:" withString:@"Interest:"];
                        if([v hasPrefix:@"fee:"])v=[v stringByReplacingOccurrencesOfString:@"fee:" withString:@"Fee:"];
                    }
                    if([v isEqualToString:@"Obtain credit:"])v=@"Take out a loan";
                    if([v isEqualToString:@"Repay credits:"])v=@"Repay a loan";
                    if([v isEqualToString:@"how much repayment:"])v=@"Repayment amount";
                    if([v isEqualToString:@"obtain how much?:"])v=@"Loan amount";
                    if([v isEqualToString:@"wieviel tilgen:"])v=@"Tilgungsbetrag";
                    if([v isEqualToString:@"wieviel aufnehmen:"])v=@"Kreditbetrag";
                    BOOL unit=[v isEqualToString:@"1000$ *"];
                    if(unit)v=g->german?@"1.000 $ ×":@"1 000 $ ×";
                    rowText(ctx,v,CGRectMake(81,s->y+(unit?1:4),unit?50:158,13),9.6,ink,s->y==41,NO);
                    continue;
                }
            }
            if(shipMarket&&!owner)ink=0x2d2018;
            if(shipMarket&&owner&&g->scene->panels[owner-1].pen==14){
                ink=0x2d2018;
                if(g->german&&s->x==31){
                    if([v hasPrefix:@"MP-Freighter"])v=[v stringByReplacingOccurrencesOfString:@"MP-Freighter" withString:@"Mehrzweckfrachter"];
                    if([v hasPrefix:@"Wieviel:"])v=[v stringByReplacingOccurrencesOfString:@"Wieviel:" withString:@"Wie viel?"];
                    if([v isEqualToString:@"Taufen Sie das Schiff auf MS"])v=@"Schiffsname (MS)";
                    if([v isEqualToString:@"Wollen Sie mehr anzahlen?"])v=@"Zusätzliche Anzahlung";
                }
                if(s->x==31&&s->y==86){
                    rowText(ctx,v,CGRectMake(31,86,273,13),10,ink,YES,NO);
                    continue;
                }
            }
            if(office==OfficeAccounts&&owner&&panelStyle[owner]!=PanelHeader){
                Panel p=g->scene->panels[owner-1];
                if(p.pen==2){
                    if(ledgerText(ctx,p,s,v,g->german))continue;
                    if(p.y==28&&(p.x==65||p.x==55)){
                        words(ctx,v,CGRectMake(73,30,174,16),9.6,0x10261b,YES);
                        continue;
                    }
                    ink=0x12251c;
                }else if(p.pen==3&&p.y==28&&p.w==317){
                    BOOL value=s->x>170;
                    rowText(ctx,v,CGRectMake(value?180:11,s->y-1,value?129:167,13),9.6,0xfff9ec,YES,value);
                    continue;
                }else if(p.pen==16||p.pen==4||p.pen==3){
                    rect.size.width=p.x+p.w-s->x-8;
                    rowText(ctx,v,rect,9.5,0xfff9ec,NO,NO);
                    continue;
                }
            }
            if(office==OfficeAccounts&&s->x==31&&s->y==32){
                if(L(WINDOW+62)&&!L(L(WINDOW+62)))v=g->german?@"Vermögen und Verbindlichkeiten":@"Assets and liabilities";
                words(ctx,v,CGRectMake(14,26,291,18),10.7,0xfff9ec,YES);
                continue;
            }
            if(office==OfficeRanking){
                if(s->x==143)rect=CGRectMake(146,162,70,16);
                if(s->x==261&&s->y>=163)rect=CGRectMake(261,s->y-1,54,16);
                CGContextSaveGState(ctx);
                castShadow(ctx,0.4,0.55,0.65,0.65);
                rowText(ctx,v,rect,9.6,0xfff9ec,s->y==161||s->x==143,NO);
                CGContextRestoreGState(ctx);
                continue;
            }
            if(office==OfficeTrend&&s->y==34){
                CGContextSaveGState(ctx);
                castShadow(ctx,0.38,0.62,0.55,0.72);
                words(ctx,v,CGRectMake(74,31,153,15.5),9.8,0xfff9ec,YES);
                CGContextRestoreGState(ctx);
                continue;
            }
            if(office==OfficePositions&&!owner&&s->y>=15)ink=0x261a14;
            if(globeVisible&&panelStyle[owner]==PanelDialog){
                Panel p=g->scene->panels[owner-1];
                // The ship card has five Classic baselines spaced 14 pixels
                // apart. Lay out the HD rows inside the brass frame instead.
                int offset=s->y-p.y-3;
                if(p.x==GlobeSize&&p.y==11&&s->x==p.x+4&&offset>=0&&offset<=56&&offset%14==0){
                    int row=offset/14;
                    CGRect inside=CGRectInset(CGRectMake(p.x,p.y,p.w,p.h),6,5);
                    CGFloat pitch=inside.size.height/5;
                    CGRect line=CGRectMake(inside.origin.x,inside.origin.y+row*pitch,inside.size.width,pitch);
                    words(ctx,shipInfoLine(m,v,row),line,row==0?9.8:9.1,row==0?0xffd489:0xfff3d9,NO);
                    continue;
                }
            }
            if(panelStyle[owner]==PanelOfficeStatus){
                CGRect status=officeStatusRect(g->scene->panels[owner-1]);
                words(ctx,v,CGRectInset(status,3,0),6.9,ink,NO);
                continue;
            }
            if(panelStyle[owner]==PanelNotice){
                CGRect notice=noticeRect(g->scene->panels[owner-1]);
                CGContextSaveGState(ctx);
                castShadow(ctx,0.32,0.5,0.55,0.68);
                words(ctx,v,CGRectInset(notice,5,0),MIN(9.8,notice.size.height*0.70),0xffffff,NO);
                CGContextRestoreGState(ctx);
                continue;
            }
            if(panelStyle[owner]==PanelHeader||panelStyle[owner]==PanelStrip){
                Panel p=g->scene->panels[owner-1];
                rect.origin.y=p.y;
                rect.size.height=p.h;
                if(panelStyle[owner]==PanelHeader){
                    rect.size.width=WIDTH-s->x-4;
                    CGContextSaveGState(ctx);
                    castShadow(ctx,0.38,0.62,0.65,0.7);
                    if(!companyHeader(ctx,g,v,rect))
                        words(ctx,v,rect,MIN(9.8,p.h*0.66),0xfff9ec,NO);
                    CGContextRestoreGState(ctx);
                    continue;
                }
                rect.size.width=MAX(0,p.x+p.w-s->x-2);
            }
        }
        if(!center&&s->x==3&&s->y==131&&panelStyle[owner]==PanelDialog){
            Panel panel=g->scene->panels[owner-1];
            if(panel.x==0&&panel.y==82&&panel.w==221){
                rowText(ctx,v,CGRectMake(6,131,208,13),9.7,ink,NO,NO);
                continue;
            }
        }
        if(!center&&s->y>=186&&s->x>120&&s->x<150&&s->w<100){
            CGRect strip=CGRectMake(s->x-3,187,WIDTH-s->x+2,12.5);
            rounded(ctx,strip,1.3,0x0c2437,0xb38a51);
            rect.origin.y=187;
            rect.size.height=strip.size.height;
        }
        if(!center&&s->w>12&&s->h>=10&&s->x>40&&s->x<120)rect.size.width=MIN(WIDTH-s->x,s->w+3);
        if(s->x==31&&s->y==161){
            rect.size.width=MIN(133,s->w);
            if([v hasSuffix:@"%"]&&[v containsString:@"    "]){
                v=[[v substringToIndex:v.length-1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                words(ctx,@"%",CGRectMake(234,162,20,13),9.2,ink,NO);
                rect.origin.y=162;
            }
        }
        CGContextSaveGState(ctx);
        if(hasShadow[i])castShadow(ctx,0.7,0.8,0.54,0.78);
        words(ctx,v,rect,MIN(s->h*0.78,rect.size.height*(center?0.69:0.76)),ink,center);
        CGContextRestoreGState(ctx);
    }
}

- (void)draw:(Game *)g classic:(const uint8_t *)rgbaBytes{
    Machine *m=&g->cpu;
    Canvas *layer=canvas(g,L(SCREEN+0x244));
    if(!layer){memset(surface,0,HDWidth*HDHeight*4);valid=NO;revision++;return;}
    const uint32_t *raw=(const uint32_t *)rgbaBytes;
    unsigned age=g->scene->signVisible?g->frame-g->scene->dockStart:0;
    BrokerLayout layout=brokerLayout(m);
    BOOL inHarbour=layer->cells[50*WIDTH+50].picture==13;
    unsigned harbourTick=inHarbour?g->scene->manoeuvre.elapsed:0;
    BOOL bridge=layer->cells[10*WIDTH+10].picture==1;
    unsigned step=bridge?L(A4-0x6cae)%DayDivisions:0;
    int hover=bridge?hoverPort(g):0;
    int event=layer->cells[0].picture-1;
    unsigned seaTick=(event==10||event==16||event==20)?g->frame:0;
    uint32_t cash=g->scene->company?L(g->scene->company+0x2c):0;
    if(valid&&lastCash==cash&&seaTick==eventTick&&hover==hoveredPort&&dayStep==step&&manoeuvreTick==harbourTick&&lastPressed==g->pressed&&broker==layout&&dockAge==age&&!memcmp(raw,oldFrame,sizeof(oldFrame))&&
       lastFloor==g->scene->liftFloor&&lastOpening==g->scene->liftOpening&&
       signX==g->scene->signX&&signY==g->scene->signY&&signVisible==g->scene->signVisible)return;
    lastPressed=g->pressed;
    lastCash=cash;
    broker=layout;
    office=officePage(g,layer);
    // The info sheet and the contract replace the offer buttons, but
    // retain the same sand, blue and taupe pens on all three floors.
    shipMarket=g->colors[0]==0xdcb&&g->colors[4]==0x059&&g->colors[14]==0xba9;
    uint32_t firstControl=L(WINDOW+62);
    marketNotice=shipMarket&&firstControl&&W(firstControl+38)==301&&!L(firstControl);
    dockAge=age;
    manoeuvreTick=harbourTick;
    eventTick=seaTick;
    if(eventFrame&&!seaTick){CGImageRelease(eventFrame);eventFrame=NULL;}
    dayStep=step;
    hoveredPort=hover;
    lastFloor=g->scene->liftFloor;lastOpening=g->scene->liftOpening;
    signX=g->scene->signX;signY=g->scene->signY;signVisible=g->scene->signVisible;
    memcpy(oldFrame,raw,sizeof(oldFrame));
    valid=YES;
    revision++;
    [self prepareArt:layer game:g];
    if(layer->cells[0].picture==SinkingOcean+1 && layer->sinking.ship && art[SinkingOcean].data){
        [self drawSinking:&layer->sinking tick:g->frame];
        return;
    }
    BOOL intro=[self drawIntro:g canvas:layer];
    BOOL captain=layer->cells[110*WIDTH+140].picture==36;
    if(captain||broker==BrokerFloors)[self prepareOverlays:g canvas:layer];
    else if(!intro)[self paintBase:g canvas:layer raw:raw];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
    if(bridge){
        [self bridge:g canvas:layer frame:raw];
        if(isTelex(layer))telexSheet(ctx);
    }
    if(captain)[self captain:g];
    if(broker==BrokerFloors)enamel(ctx,CGRectMake(0,0,WIDTH,HEIGHT),0,0x3c3c82,0x2a2a6c);
    if(!intro){
        if(layer->cells[70*WIDTH+80].picture==7)[self lift:g];
        if(!bridge&&globeVisible&&globeReady)[self drawGlobe:g->scene];
        if(layer->cells[114*WIDTH+124].picture==2)fuelGlass(ctx,indices);
        if(layer->cells[112*WIDTH+87].picture==22)radarSignals(ctx,g->scene,layer,indices);
        [self drawPanels:g canvas:layer];
        if(inHarbour)[self harbour:g];
        [self controls:g captain:captain];
    }
    [self labels:g canvas:layer bridge:bridge];
    [NSGraphicsContext restoreGraphicsState];
    CGContextFlush(ctx);
}
@end
