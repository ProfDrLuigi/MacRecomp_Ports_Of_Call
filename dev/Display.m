#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import "HDView.h"
#import "Media.h"
#import "Localization.h"

@interface Display : NSObject
@property(nonatomic,readonly) CAMetalLayer *layer;
@property(nonatomic,readonly) NSRect viewport;
@property(nonatomic) BOOL hd;
- (instancetype)initWithError:(NSError **)error;
- (BOOL)present:(Game *)game;
@end

@protocol FrameRenderer <NSObject>
- (instancetype)initWithLayer:(CAMetalLayer *)layer library:(id<MTLLibrary>)library textures:(NSArray<id<MTLTexture>> *)textures error:(NSError **)error;
- (BOOL)ready;
- (BOOL)submit:(id<CAMetalDrawable>)drawable texture:(id<MTLTexture>)texture viewport:(NSRect)rect;
@end

@interface CompatibleRenderer : NSObject <FrameRenderer>
@end
@implementation CompatibleRenderer {
    id<MTLCommandQueue> queue;
    id<MTLCommandBuffer> previous;
    id<MTLRenderPipelineState> pipeline;
}
- (instancetype)initWithLayer:(CAMetalLayer *)layer library:(id<MTLLibrary>)library textures:(NSArray<id<MTLTexture>> *)textures error:(NSError **)error {
    if(!(self=[super init]))return nil;
    id<MTLDevice> device=layer.device;
    queue=[device newCommandQueue];
    MTLRenderPipelineDescriptor *descriptor=[MTLRenderPipelineDescriptor new];
    descriptor.vertexFunction=[library newFunctionWithName:@"screenVertex"];
    descriptor.fragmentFunction=[library newFunctionWithName:@"screenFragment"];
    descriptor.colorAttachments[0].pixelFormat=layer.pixelFormat;
    pipeline=[device newRenderPipelineStateWithDescriptor:descriptor error:error];
    return queue&&pipeline?self:nil;
}
- (BOOL)ready {
    return !previous||previous.status>=MTLCommandBufferStatusCompleted;
}
- (BOOL)submit:(id<CAMetalDrawable>)drawable texture:(id<MTLTexture>)texture viewport:(NSRect)rect {
    MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture=drawable.texture;
    pass.colorAttachments[0].loadAction=MTLLoadActionClear;
    pass.colorAttachments[0].clearColor=MTLClearColorMake(0.018,0.023,0.03,1);
    pass.colorAttachments[0].storeAction=MTLStoreActionStore;
    id<MTLCommandBuffer> buffer=[queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder=[buffer renderCommandEncoderWithDescriptor:pass];
    if(!encoder)return NO;
    [encoder setViewport:(MTLViewport){rect.origin.x,rect.origin.y,rect.size.width,rect.size.height,0,1}];
    [encoder setRenderPipelineState:pipeline];
    [encoder setFragmentTexture:texture atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [buffer presentDrawable:drawable];
    [buffer commit];
    previous=buffer;
    return YES;
}
@end

API_AVAILABLE(macos(26.0))
@interface Metal4Renderer : NSObject <FrameRenderer>
@end
@implementation Metal4Renderer {
    id<MTL4CommandQueue> queue;
    id<MTL4CommandAllocator> allocator;
    id<MTL4CommandBuffer> commands;
    id<MTL4ArgumentTable> bindings;
    id<MTLRenderPipelineState> pipeline;
    id<MTLResidencySet> resources;
    id<MTLSharedEvent> event;
    uint64_t frame;
}
- (instancetype)initWithLayer:(CAMetalLayer *)layer library:(id<MTLLibrary>)library textures:(NSArray<id<MTLTexture>> *)textures error:(NSError **)error {
    if(!(self=[super init]))return nil;
    id<MTLDevice> device=layer.device;
    queue=[device newMTL4CommandQueue];
    allocator=[device newCommandAllocator];
    commands=[device newCommandBuffer];
    event=[device newSharedEvent];
    MTL4LibraryFunctionDescriptor *vertex=[MTL4LibraryFunctionDescriptor new];
    vertex.library=library;
    vertex.name=@"screenVertex";
    MTL4LibraryFunctionDescriptor *fragment=[MTL4LibraryFunctionDescriptor new];
    fragment.library=library;
    fragment.name=@"screenFragment";
    MTL4RenderPipelineDescriptor *descriptor=[MTL4RenderPipelineDescriptor new];
    descriptor.vertexFunctionDescriptor=vertex;
    descriptor.fragmentFunctionDescriptor=fragment;
    descriptor.colorAttachments[0].pixelFormat=layer.pixelFormat;
    id<MTL4Compiler> compiler=[device newCompilerWithDescriptor:[MTL4CompilerDescriptor new] error:error];
    pipeline=[compiler newRenderPipelineStateWithDescriptor:descriptor compilerTaskOptions:nil error:error];
    if(!pipeline)return nil;
    MTL4ArgumentTableDescriptor *argumentDescriptor=[MTL4ArgumentTableDescriptor new];
    argumentDescriptor.maxTextureBindCount=1;
    bindings=[device newArgumentTableWithDescriptor:argumentDescriptor error:error];
    resources=[device newResidencySetWithDescriptor:[MTLResidencySetDescriptor new] error:error];
    if(!queue||!commands||!allocator||!event||!bindings||!resources)return nil;
    for(id<MTLTexture> texture in textures)[resources addAllocation:texture];
    [resources commit];
    [queue addResidencySet:resources];
    [queue addResidencySet:layer.residencySet];
    return self;
}
- (BOOL)ready {
    return !frame||[event waitUntilSignaledValue:frame timeoutMS:100];
}
- (BOOL)submit:(id<CAMetalDrawable>)drawable texture:(id<MTLTexture>)texture viewport:(NSRect)rect {
    [bindings setTexture:texture.gpuResourceID atIndex:0];
    [allocator reset];
    [commands beginCommandBufferWithAllocator:allocator];
    MTL4RenderPassDescriptor *pass=[MTL4RenderPassDescriptor new];
    pass.colorAttachments[0].texture=drawable.texture;
    pass.colorAttachments[0].loadAction=MTLLoadActionClear;
    pass.colorAttachments[0].clearColor=MTLClearColorMake(0.018,0.023,0.03,1);
    pass.colorAttachments[0].storeAction=MTLStoreActionStore;
    id<MTL4RenderCommandEncoder> encoder=[commands renderCommandEncoderWithDescriptor:pass];
    [encoder setViewport:(MTLViewport){rect.origin.x,rect.origin.y,rect.size.width,rect.size.height,0,1}];
    [encoder setRenderPipelineState:pipeline];
    [encoder setArgumentTable:bindings atStages:MTLRenderStageFragment];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [commands endCommandBuffer];
    [queue waitForDrawable:drawable];
    id<MTL4CommandBuffer> list[]={commands};
    [queue commit:list count:1];
    [queue signalDrawable:drawable];
    [drawable present];
    [queue signalEvent:event value:++frame];
    return YES;
}
@end

@implementation Display {
    id<FrameRenderer> renderer;
    id<MTLTexture> pixels,hdPixels;
    HDView *artwork;
    NSUInteger uploadedRevision;
    uint8_t surface[WIDTH*HEIGHT*4];
}
- (instancetype)initWithError:(NSError **)error {
    if (!(self=[super init])) return nil;
    id<MTLDevice> device=MTLCreateSystemDefaultDevice();
    if(!device)return nil;
    _layer=[CAMetalLayer layer];
    _layer.device=device;
    _layer.pixelFormat=MTLPixelFormatBGRA8Unorm;
    _layer.opaque=YES;
    _layer.framebufferOnly=YES;
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    _layer.colorspace=space;
    CGColorSpaceRelease(space);
    BOOL useMetal4=NO;
    if(@available(macOS 26.0,*)){
        useMetal4=[device supportsFamily:MTLGPUFamilyMetal4];
    }
    NSArray *args=NSProcessInfo.processInfo.arguments;
    if([args containsObject:@"--smoke"]&&[args containsObject:@"--compat"])useMetal4=NO;
    NSURL *url=[NSBundle.mainBundle URLForResource:useMetal4?@"display":@"compat" withExtension:@"metallib"];
    if(!url)return nil;
    id<MTLLibrary> library=[device newLibraryWithURL:url error:error];
    if(!library)return nil;
    MTLTextureDescriptor *texture=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:WIDTH height:HEIGHT mipmapped:NO];
    texture.storageMode=device.hasUnifiedMemory?MTLStorageModeShared:MTLStorageModeManaged;
    texture.usage=MTLTextureUsageShaderRead;
    pixels=[device newTextureWithDescriptor:texture];
    texture.width=HDWidth;texture.height=HDHeight;
    hdPixels=[device newTextureWithDescriptor:texture];
    if(!pixels||!hdPixels)return nil;
    NSArray *textures=@[pixels,hdPixels];
    if(@available(macOS 26.0,*)){
        if(useMetal4)renderer=[[Metal4Renderer alloc] initWithLayer:_layer library:library textures:textures error:error];
    }
    if(!useMetal4)renderer=[[CompatibleRenderer alloc] initWithLayer:_layer library:library textures:textures error:error];
    return renderer?self:nil;
}
- (NSRect)viewport {
    CGSize size=_layer.drawableSize;
    double scale=MIN(size.width/WIDTH,size.height/HEIGHT);
    double width=floor(WIDTH*scale),height=floor(HEIGHT*scale);
    return NSMakeRect(floor((size.width-width)/2),floor((size.height-height)/2),width,height);
}
- (void)cursor:(Game *)game {
    if(!game->pointer||game->pointerWidth!=16||game->pointerHeight>32)return;
    Machine *m=&game->cpu;
    for(int y=0;y<game->pointerHeight;y++){
        unsigned a=W(game->pointer+4+y*4),b=W(game->pointer+6+y*4);
        for(int x=0;x<16;x++){
            unsigned bit=0x8000>>x;
            unsigned pen=!!(a&bit)+2*!!(b&bit);
            int dx=game->x+x+game->offsetX,dy=game->y+y+game->offsetY;
            if(!pen||dx<0||dy<0||dx>=WIDTH||dy>=HEIGHT)continue;
            uint8_t *pixel=surface+4*(dy*WIDTH+dx);
            pixel[0]=pen==1?255:pen==2?0:255;
            pixel[1]=pen==1?128:pen==2?0:255;
            pixel[2]=pen==1?0:pen==2?0:255;
        }
    }
}
- (BOOL)present:(Game *)game {
    // The CPU writes the same texture on subsequent frames. Wait until the
    // GPU has finished sampling it before replacing its contents.
    if(![renderer ready])return NO;
    id<CAMetalDrawable> drawable=[_layer nextDrawable];
    if(!drawable)return NO;
    drawFrame(game,surface);
    if(_hd){
        if(!artwork)artwork=[[HDView alloc] initWithResources:POCMediaRoot().fileSystemRepresentation german:game->german];
        if(!artwork)return NO;
        [artwork draw:game classic:surface];
        if(artwork.revision!=uploadedRevision){
            [hdPixels replaceRegion:MTLRegionMake2D(0,0,HDWidth,HDHeight) mipmapLevel:0 withBytes:artwork.pixels bytesPerRow:HDWidth*4];
            uploadedRevision=artwork.revision;
        }
    }else{
        classicLegends(game,surface);
        if(unicodeGame())localizeClassic(game,surface);
        [self cursor:game];
        [pixels replaceRegion:MTLRegionMake2D(0,0,WIDTH,HEIGHT) mipmapLevel:0 withBytes:surface bytesPerRow:WIDTH*4];
    }
    return [renderer submit:drawable texture:_hd?hdPixels:pixels viewport:self.viewport];
}
@end
