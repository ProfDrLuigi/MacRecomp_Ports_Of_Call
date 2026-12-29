#import "Localization.h"
#import <CoreText/CoreText.h>

// Keep the simulation's byte strings and saved data in their original encoding.
// Only the native display layer expands formatted lines to Unicode.
static const char catalog[] =
#include "Translations.inc"
;
static NSInteger selected;
static NSDictionary *data;
static NSMutableDictionary *cache;
static NSArray<NSRegularExpression *> *patterns;
static NSArray<NSString *> *keys;
static NSRegularExpression *spaces;
NSArray<NSString *> *languageNames(void){
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSData *bytes=[NSData dataWithBytesNoCopy:(void *)catalog length:sizeof(catalog)-1 freeWhenDone:NO];
        data=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
        NSCAssert(data!=nil,@"Invalid language data");
        cache=[NSMutableDictionary dictionary];
        spaces=[NSRegularExpression regularExpressionWithPattern:@"\\s+" options:0 error:NULL];
        NSMutableArray *rules=[NSMutableArray array],*formats=[NSMutableArray array];
        // Longer patterns take priority over shorter prefixes.
        NSArray *order=[[data[@"game"] allKeys] sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){
            if(a.length==b.length)return [a compare:b];
            return a.length>b.length?NSOrderedAscending:NSOrderedDescending;
        }];
        for(NSString *key in order){
            if(![key containsString:@"#"]&&![key containsString:@"~"])continue;
            NSMutableString *pattern=[NSMutableString stringWithString:@"^"];
            for(NSUInteger i=0;i<key.length;i++){
                unichar c=[key characterAtIndex:i];
                if(c=='#')[pattern appendString:@"([+-]?[0-9]+)"];
                else if(c=='~')[pattern appendString:@"(.+?)"];
                else if(c==' ')[pattern appendString:@" *"];
                else [pattern appendString:[NSRegularExpression escapedPatternForString:[key substringWithRange:NSMakeRange(i,1)]]];
            }
            [pattern appendString:@"$"];
            [rules addObject:[NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL]];
            [formats addObject:key];
        }
        patterns=rules;keys=formats;
    });
    return data[@"names"];
}
void selectLanguage(NSInteger index){
    selected=(NSUInteger)index<languageNames().count?index:0;
    [cache removeAllObjects];
}
NSString *languageCode(void){return data[@"codes"][selected];}
BOOL unicodeGame(void){return selected>=2;}
NSString *appText(NSString *key){return data[@"ui"][key][selected]?:key;}

static NSString *resolve(NSString *source){
    NSString *s=[spaces stringByReplacingMatchesInString:source options:0 range:NSMakeRange(0,source.length) withTemplate:@" "];
    s=[[s stringByReplacingOccurrencesOfString:@" :" withString:@":"] stringByReplacingOccurrencesOfString:@"$ " withString:@"$"];
    s=[s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSDictionary *labels=data[@"game"];
    NSString *exact=labels[s.lowercaseString][selected-2];
    if(exact)return exact;
    for(NSUInteger i=0;i<patterns.count;i++){
        NSTextCheckingResult *match=[patterns[i] firstMatchInString:s options:0 range:NSMakeRange(0,s.length)];
        if(!match)continue;
        NSString *key=keys[i],*fmt=labels[key][selected-2];
        NSMutableString *out=[NSMutableString string];
        for(NSUInteger j=0;j<fmt.length;j++){
            if([fmt characterAtIndex:j]=='$'&&j+1<fmt.length){
                NSUInteger idx=[fmt characterAtIndex:j+1]-'0';
                if(idx>0&&idx<match.numberOfRanges){
                    NSString *value=[s substringWithRange:[match rangeAtIndex:idx]];
                    // Expand the embedded cargo/ship type, never a player's name.
                    if(idx==1&&([key containsString:@"brt million"]||[key hasPrefix:@"freight:"]||[key hasPrefix:@"with:"]))
                        value=labels[value.lowercaseString][selected-2]?:value;
                    [out appendString:value];
                    j++;continue;
                }
            }
            [out appendString:[fmt substringWithRange:NSMakeRange(j,1)]];
        }
        return out;
    }
    return source;
}
NSString *gameText(NSString *source){
    if(!unicodeGame()||!source.length)return source;
    NSString *value=cache[source];
    if(!value){
        if(cache.count>2048)[cache removeAllObjects];
        value=resolve(source);
        cache[source]=[value copy];
    }
    return value;
}

// Paint translated legends into the final Classic frame, never into game
// bitplanes. Re-use the original label bounds, ink and paper colours.
static unsigned rgb12(unsigned v){
    return ((v>>8&15)*17<<16)|((v>>4&15)*17<<8)|((v&15)*17);
}
static void ink(CGContextRef ctx,unsigned v){
    CGContextSetRGBFillColor(ctx,(v>>16)/255.,(v>>8&255)/255.,(v&255)/255.,1);
}
static void caption(CGContextRef ctx,NSString *t,CGRect box,int paper,unsigned color,BOOL center){
    if(box.size.width<1||box.size.height<1)return;
    if(paper>=0){ink(ctx,paper);CGContextFillRect(ctx,box);}
    if(!t.length)return;
    CGFloat size=MIN(box.size.height,box.size.height<10?9:12);
    NSFont *font=[NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
    if(selected==5)font=[NSFont fontWithName:@"HiraginoSans-W5" size:size]?:font;
    if(selected==6)font=[NSFont fontWithName:@"PingFangSC-Medium" size:size]?:font;
    NSDictionary *attrs=@{NSFontAttributeName:font,(__bridge NSString *)kCTForegroundColorFromContextAttributeName:@YES};
    NSAttributedString *text=[[NSAttributedString alloc] initWithString:t attributes:attrs];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    CGRect bounds=CTLineGetBoundsWithOptions(line,kCTLineBoundsUseGlyphPathBounds);
    CGFloat scale=MIN(1,box.size.width/MAX(1,bounds.size.width));
    CGFloat yscale=MIN(1,box.size.height/MAX(1,bounds.size.height));
    CGFloat x=center?CGRectGetMidX(box)-scale*CGRectGetMidX(bounds):box.origin.x;
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx,box);
    ink(ctx,color);
    CGContextTranslateCTM(ctx,round(x),round(CGRectGetMidY(box)+yscale*CGRectGetMidY(bounds)));
    CGContextScaleCTM(ctx,scale,-yscale);
    CGContextSetTextMatrix(ctx,CGAffineTransformIdentity);
    CGContextSetTextPosition(ctx,0,0);
    CTLineDraw(line,ctx);
    CFRelease(line);
    CGContextRestoreGState(ctx);
}
void localizeClassic(Game *g,uint8_t *rgba){
    Machine *m=&g->cpu;
    Canvas *c=canvas(g,L(SCREEN+0x244));
    if(!c||!unicodeGame())return;
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(rgba,WIDTH,HEIGHT,8,4*WIDTH,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if(!ctx)return;
    CGContextTranslateCTM(ctx,0,HEIGHT);
    CGContextScaleCTM(ctx,1,-1);
    CGContextSetShouldSmoothFonts(ctx,false);
    int id=c->cells[10*WIDTH+10].picture-1;
    BOOL telex=c->cells[46*WIDTH+67].picture==37;
#define LEGEND(key,x,y,w,h,paper,color) caption(ctx,gameText(@key),CGRectMake(x,y,w,h),paper,color,YES)
    if(id==0){
        if(!telex&&(!L(WINDOW+62)||sx(L(WINDOW+62)+6)!=51)){
            LEGEND("GLOBE",254,48,60,11,0x999999,0xffffff);
            LEGEND("OFFICE",256,91,57,11,0x999999,0xffffff);
        }
        LEGEND("SHIP BROKER",256,132,57,17,0x999999,0xffffff);
        LEGEND("SIMULATION TIME",83,154,163,10,0x777777,0xffff88);
        LEGEND("WEEKS",165,184,33,9,0x777777,0xffffff);
        LEGEND("YEARS",225,184,22,9,0x777777,0xffffff);
    }else if(c->cells[110*WIDTH+140].picture==36){
        LEGEND("ORDERS",41,108,70,23,0xffffff,0);
        NSArray *labels=@[@"REPAIR",@"REFUEL",@"CHARTER",@"LAY UP",@"LOAD"];
        for(int i=0;i<5;i++)caption(ctx,gameText(labels[i]),CGRectMake(41,134+i*12,69,9),0xffffff,0,YES);
    }else if(id==1){
        LEGEND("Please refuel",16,29,158,15,0x776655,0xffffff);
        LEGEND("Bunker C oil",169,126,145,15,0xaa9988,0xffffff);
        LEGEND("0.9 to 1.08 g/cm³",169,142,145,15,0xaa9988,0xffffff);
        LEGEND("at 15 °C",169,158,145,15,0xaa9988,0xffffff);
    }else if(id==7){
        LEGEND("days",54,164,37,11,0x774433,0xffffff);
        LEGEND("days",155,164,37,11,0x774433,0xffffff);
        LEGEND("Today",257,164,43,11,0x774433,0xffffff);
    }else if(id==8&&c->cells[199*WIDTH+319].picture==9){
        LEGEND("Developed by",0,2,320,31,0x997766,0xffff88);
        LEGEND("Additional graphics by R. E. La Barre and J. D. Sachs",0,174,320,25,0x997766,0xffff88);
    }
#undef LEGEND
    int visible[MaxLabels+1]={0};
    for(int p=0;p<PixelCount;p++)visible[c->cells[p].label]++;
    if(telex){
        for(int row=0;row<9;row++){
            int y=54+row*10;
            NSMutableString *line=[NSMutableString string];
            for(int x=81;x<250;x++){
                int k=c->cells[y*WIDTH+x].label;
                if(!k)continue;
                Label *s=g->scene->labels+k-1;
                if(s->x==x&&s->y==y&&s->h==8)[line appendString:[NSString stringWithCString:s->text encoding:NSISOLatin1StringEncoding]];
            }
            if(line.length)caption(ctx,gameText(line),CGRectMake(81,y,165,9),0xffffff,row?0:0xff0000,NO);
        }
    }
    for(int i=1;i<=g->scene->labelCount;i++){
        Label *s=g->scene->labels+i-1;
        if(!visible[i]||s->x<0||s->y<0||s->x>=WIDTH||s->y>=HEIGHT)continue;
        if(telex&&s->y>=54&&s->y<144&&s->h==8)continue;
        NSString *source=[NSString stringWithCString:s->text encoding:NSISOLatin1StringEncoding];
        NSString *translated=gameText(source);
        if([translated isEqualToString:source])continue;
        BOOL input=NO;
        int n=0;
        for(uint32_t p=L(WINDOW+62);p&&n++<96;p=L(p))
            if((W(p+16)&7)==4&&s->x==sx(p+4)+3&&s->y==sx(p+6)+2){input=YES;break;}
        if(input)continue;
        // Only clear pixels that still belong to this label. A new
        // dialog may already have covered part of the underlying text.
        int last=MIN(WIDTH,s->x+s->w),bottom=MIN(HEIGHT,s->y+s->h);
        for(int y=s->y;y<bottom;y++){
            for(int x=s->x;x<last;x++){
                int pos=y*WIDTH+x;
                Cell z=c->cells[pos];
                if(z.label!=i)continue;
                unsigned bg=rgb12(g->colors[z.paper&31]);
                uint8_t *dst=rgba+pos*4;
                dst[0]=bg>>16;dst[1]=bg>>8;dst[2]=bg;
            }
        }
        if(visible[i]<(last-s->x)*(bottom-s->y)*0.90)continue;
        CGRect box=CGRectMake(s->x,s->y,last-s->x,bottom-s->y);
        caption(ctx,translated,box,-1,rgb12(g->colors[s->color&31]),NO);
    }
    CGContextRelease(ctx);
}
