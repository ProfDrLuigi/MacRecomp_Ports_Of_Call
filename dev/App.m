#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#import <GameController/GameController.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/CAMetalLayer.h>
#import "HDView.h"
#import "Localization.h"
#import "Autosave.h"
#import "Soundtrack.h"
#define POC_MEDIA_INSTALLER
#import "Media.h"
#ifdef POC_WRAPPER
#import "GameImport.h"
#endif

@interface Display : NSObject
@property(nonatomic,readonly) CAMetalLayer *layer;
@property(nonatomic,readonly) NSRect viewport;
@property(nonatomic) BOOL hd;
- (instancetype)initWithError:(NSError **)error;
- (BOOL)present:(Game *)game;
@end

@interface PortView : NSView
@property(nonatomic) Display *display;
@property(nonatomic) Game *game;
@property(nonatomic) BOOL paused;
@property(nonatomic) NSMenu *gameMenu;
@end

@interface App : NSObject <NSApplicationDelegate,NSWindowDelegate,NSMenuItemValidation,WKNavigationDelegate>
- (void)start:(id)sender;
- (void)showLauncher:(id)sender;
- (void)pause:(id)sender;
- (void)project:(NSMenuItem *)sender;
@end

static NSUserDefaults *settings(void){return NSUserDefaults.standardUserDefaults;}
static NSString *profileKey(NSString *name){
    return [NSString stringWithFormat:@"profile%ld.%@",(long)[settings() integerForKey:@"profile"],name];
}
static void confirm(Game *game){
    Machine *m=&game->cpu;
    if(game->active){typed(game,13);return;}
    uint32_t first=0;
    for(uint32_t p=L(WINDOW+62);p;p=L(p)){
        int idNumber=W(p+38);
        if(idNumber==1||idNumber==301||idNumber==30401){first=p;break;}
    }
    if(first){
        int x=sx(first+4)+W(first+8)/2,y=sx(first+6)+W(first+10)/2;
        setMouse(game,x,y,1);
        setMouse(game,x,y,0);
    }else key(game,0x44,0);
}

@implementation PortView
- (BOOL)acceptsFirstResponder{return YES;}
- (BOOL)isFlipped{return YES;}
- (void)layout {
    [super layout];
    CGFloat scale=self.window.backingScaleFactor;
    _display.layer.contentsScale=scale;
    _display.layer.drawableSize=NSMakeSize(self.bounds.size.width*scale,self.bounds.size.height*scale);
}
- (void)viewDidChangeBackingProperties{[self setNeedsLayout:YES];}
- (void)resetCursorRects {
    if(_display.hd&&_game&&!_paused){
        [self addCursorRect:self.bounds cursor:hdAnchorCursor()];
    }else if(_game&&_game->pointer&&_game->pointerWidth==16&&_game->pointerHeight>1&&!_paused){
        NSImage *clear=[[NSImage alloc] initWithSize:NSMakeSize(1,1)];
        [self addCursorRect:self.bounds cursor:[[NSCursor alloc] initWithImage:clear hotSpot:NSZeroPoint]];
    }else [self addCursorRect:self.bounds cursor:NSCursor.arrowCursor];
}
- (void)mouse:(NSEvent *)event down:(int)down {
    if(_paused||!_game)return;
    NSPoint pos=[self convertPoint:event.locationInWindow fromView:nil];
    NSRect rect=_display.viewport;
    CGFloat scale=self.window.backingScaleFactor;
    int x=floor((pos.x*scale-rect.origin.x)*WIDTH/rect.size.width);
    int y=floor((pos.y*scale-rect.origin.y)*HEIGHT/rect.size.height);
    if((x<0||x>=WIDTH||y<0||y>=HEIGHT)&&!_game->buttons)return;
    if(_display.hd){
        hdMapControlPointer(_game,&x,&y);
    }
    setMouse(_game,MAX(0,MIN(WIDTH-1,x)),MAX(0,MIN(HEIGHT-1,y)),down);
}
- (void)mouseMoved:(NSEvent *)e{[self mouse:e down:0];}
- (void)mouseDown:(NSEvent *)e{[self mouse:e down:1];}
- (void)mouseDragged:(NSEvent *)e{[self mouse:e down:1];}
- (void)mouseUp:(NSEvent *)e{[self mouse:e down:0];}
- (void)rightMouseDown:(NSEvent *)e {
    if(_paused||!_game)return;
    [NSMenu popUpContextMenu:_gameMenu withEvent:e forView:self];
}
- (void)keyDown:(NSEvent *)e {
    if(_paused||!_game)return;
    if(e.keyCode==36||e.keyCode==76){confirm(_game);return;}
    if(_game->active){
        if(e.keyCode==123||e.keyCode==124){typed(_game,e.keyCode==123?0x100:0x101);return;}
        if(e.keyCode==51||e.keyCode==117){typed(_game,e.keyCode==51?8:127);return;}
        if(e.keyCode==48){typed(_game,9);return;}
        NSData *bytes=[e.characters dataUsingEncoding:NSISOLatin1StringEncoding];
        for(NSUInteger i=0;i<bytes.length;i++) typed(_game,((const uint8_t *)bytes.bytes)[i]);
        return;
    }
    if(e.keyCode==49){if(!e.isARepeat)setMouse(_game,_game->x,_game->y,1);return;}
    if(e.keyCode==53){key(_game,0x45,0);return;}
    if(e.keyCode>=123&&e.keyCode<=126){
        int dx=e.keyCode==123?-1:e.keyCode==124?1:0;
        int dy=e.keyCode==125?1:e.keyCode==126?-1:0;
        setMouse(_game,MAX(0,MIN(319,_game->x+dx*3)),MAX(0,MIN(199,_game->y+dy*3)),_game->buttons);
    }
}
- (void)keyUp:(NSEvent *)e {
    if(!_paused&&_game&&e.keyCode==49&&_game->buttons)setMouse(_game,_game->x,_game->y,0);
}
@end

static NSTextField *label(NSString *text, NSRect bounds, CGFloat size, NSFontWeight weight) {
    NSTextField *field=[NSTextField labelWithString:text];
    field.frame=bounds;
    field.font=[NSFont systemFontOfSize:size weight:weight];
    return field;
}
static NSButton *button(NSString *title, id target, SEL action, NSRect bounds) {
    NSButton *control=[NSButton buttonWithTitle:title target:target action:action];
    control.frame=bounds;
    return control;
}
static NSMenuItem *item(NSMenu *menu,NSString *name,SEL action,NSString *key,id target) {
    NSMenuItem *entry=[menu addItemWithTitle:name action:action keyEquivalent:key];
    entry.target=target;
    return entry;
}

// Separate views for the menu bar and the in-game context menu.
@interface VolumeRow : NSView
@property(nonatomic,readonly) NSSlider *slider;
@property(nonatomic,readonly) NSTextField *percent;
@end

@implementation VolumeRow
- (instancetype)initWithTitle:(NSString *)title target:(id)target action:(SEL)action {
    if(!(self=[super initWithFrame:NSMakeRect(0,0,274,31)]))return nil;
    [self addSubview:label(title,NSMakeRect(20,6,56,19),13,NSFontWeightRegular)];
    _slider=[NSSlider sliderWithValue:0 minValue:0 maxValue:100 target:target action:action];
    _slider.continuous=YES;
    _slider.frame=NSMakeRect(78,4,132,23);
    [_slider setAccessibilityLabel:[title stringByAppendingString:@" – Lautstärke"]];
    [self addSubview:_slider];
    _percent=label(@"",NSMakeRect(212,6,46,19),12,NSFontWeightRegular);
    _percent.alignment=NSTextAlignmentRight;
    [self addSubview:_percent];
    return self;
}
// A target also keeps AppKit's automatic menu validation from disabling
// the slider row when no project actions are available.
- (void)focusSlider:(id)sender {
    [self.window makeFirstResponder:_slider];
}
- (void)showLevel:(NSInteger)level {
    _slider.integerValue=level;
    _percent.stringValue=[NSString stringWithFormat:@"%ld %%",(long)level];
}
@end

@implementation App {
    NSWindow *launcher,*window,*manualWindow;
    WKWebView *reader;
    NSButton *manualButton,*playButton;
    NSImageView *cover;
    NSTextField *gameVersion,*appVersion;
    NSMapTable<NSMenuItem *,NSString *> *menuKeys;
    NSMenuItem *manualItem,*contextManual,*helpTitle,*findManual;
    BOOL keepPaused;
    NSTextField *hint;
    PortView *view;
    Game *game;
    POCSoundtrack *soundtrack;
    NSMenu *gameMenu;
    NSMutableArray<VolumeRow *> *levels;
    AVAudioEngine *engine;
    AVAudioPlayerNode *speaker;
    AVAudioFormat *format;
    NSTimer *timer;
    NSPopUpButton *language;
    NSSegmentedControl *mode;
    double controllerDeadZone,controllerSensitivity;
    int controllerBindings[5];
    NSButton *sound,*fullscreen;
    NSTimeInterval lastTime,accumulated;
    double restX,restY;
    int buttons;
    BOOL smoking,paused,terminating,wasPointer;
    unsigned smokeFrames;
    NSString *saveFolder;
    NSData *checkpoint;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [settings() registerDefaults:@{@"sound":@YES,@"musicLevel":@45,@"effectsLevel":@100,
                                    @"musicMuted":@NO,@"effectsMuted":@NO,@"full":@NO,@"profile":@0,@"language":@0,@"hd":@YES}];
    // Keyboard and mouse are always available. Preserve existing mappings
    // for an optional gamepad without depending on launcher controls.
    NSArray *names=@[@"A",@"B",@"X",@"Y",@"Menu"];
    NSArray *defaults=@[@1,@4,@2,@3,@5];
    NSMutableDictionary *padDefaults=[@{profileKey(@"dead"):@0.15,profileKey(@"speed"):@1.0} mutableCopy];
    for(int i=0;i<5;i++)padDefaults[profileKey(names[i])]=defaults[i];
    [settings() registerDefaults:padDefaults];
    controllerDeadZone=[settings() doubleForKey:profileKey(@"dead")];
    controllerSensitivity=[settings() doubleForKey:profileKey(@"speed")];
    for(int i=0;i<5;i++)controllerBindings[i]=(int)[settings() integerForKey:profileKey(names[i])];
    [self buildMenus];
    [self buildLauncher];
    if(@available(macOS 14.0,*))[NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];
    [launcher makeKeyAndOrderFront:nil];
    smoking=[NSProcessInfo.processInfo.arguments containsObject:@"--smoke"];
    [self prepareMedia];
}
- (void)prepareMedia {
    playButton.enabled=NO;
    hint.stringValue=@"work.zip  ·  98.5 MiB …";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        installMedia(^(NSString *failure){
            dispatch_async(dispatch_get_main_queue(),^{
                if(failure){
                    if(self->smoking){NSLog(@"Media: %@",failure);exit(1);}
                    NSAlert *alert=[NSAlert new];
                    alert.messageText=@"HD + Music · work.zip";
                    alert.informativeText=failure;
                    [alert addButtonWithTitle:appText(@"Erneut versuchen")];
                    [alert addButtonWithTitle:appText(@"Ports of Call beenden")];
                    if([alert runModal]==NSAlertFirstButtonReturn)[self prepareMedia];
                    else [NSApp terminate:nil];
                    return;
                }
                self->cover.image=[[NSImage alloc] initWithContentsOfURL:[POCMediaRoot() URLByAppendingPathComponent:@"Launcher.png"]];
                [self updateManualTitles];
                self->playButton.enabled=YES;
                if(self->smoking)[self start:nil];
            });
        });
    });
}
- (void)addMixerToMenu:(NSMenu *)menu {
    [menu addItem:NSMenuItem.separatorItem];
    for(NSInteger channel=0;channel<2;channel++){
        NSString *name=channel?@"Effekte":@"Musik";
        VolumeRow *row=[[VolumeRow alloc] initWithTitle:name target:self action:@selector(changeLevel:)];
        row.slider.tag=channel;
        [levels addObject:row];
        NSMenuItem *entry=item(menu,name,@selector(focusSlider:),@"",row);
        entry.view=row;
    }
    item(menu,@"Musik stummschalten",@selector(toggleMute:),@"",self).tag=0;
    item(menu,@"Effekte stummschalten",@selector(toggleMute:),@"",self).tag=1;
}
- (void)updateMix {
    NSInteger music=[settings() integerForKey:@"musicLevel"];
    NSInteger effects=[settings() integerForKey:@"effectsLevel"];
    for(VolumeRow *row in levels)[row showLevel:row.slider.tag?effects:music];
    soundtrack.volume=sound.state&&![settings() boolForKey:@"musicMuted"]?music/100.f:0;
    speaker.volume=sound.state&&![settings() boolForKey:@"effectsMuted"]?effects/100.f:0;
}
- (void)changeLevel:(NSSlider *)slider {
    [settings() setInteger:slider.integerValue forKey:slider.tag?@"effectsLevel":@"musicLevel"];
    [self updateMix];
}
- (void)toggleMute:(NSMenuItem *)sender {
    NSString *key=sender.tag?@"effectsMuted":@"musicMuted";
    [settings() setBool:![settings() boolForKey:key] forKey:key];
    [self updateMix];
}
- (void)buildMenus {
    NSMenu *bar=[NSMenu new];
    NSApp.mainMenu=bar;
    NSMenu *app=[NSMenu new];
    [bar addItemWithTitle:@"Ports of Call" action:nil keyEquivalent:@""].submenu=app;
    item(app,@"Über Ports of Call",@selector(orderFrontStandardAboutPanel:),@"",NSApp);
    item(app,@"Einstellungen …",@selector(showLauncher:),@",",self);
    [app addItem:NSMenuItem.separatorItem];
    item(app,@"Ports of Call beenden",@selector(terminate:),@"q",NSApp);
    NSMenu *project=[NSMenu new];
    [bar addItemWithTitle:@"Projekt" action:nil keyEquivalent:@""].submenu=project;
    item(project,@"Laden …",@selector(project:),@"o",self).tag=2;
    item(project,@"Speichern",@selector(project:),@"s",self).tag=3;
    NSMenuItem *saveAs=item(project,@"Speichern unter …",@selector(project:),@"S",self);
    saveAs.tag=4;
    [project addItem:NSMenuItem.separatorItem];
    item(project,@"Spielinfo …",@selector(project:),@"",self).tag=0;
    item(project,@"Spiel beenden …",@selector(project:),@"",self).tag=8;
    NSMenu *controls=[NSMenu new];
    [bar addItemWithTitle:@"Spiel" action:nil keyEquivalent:@""].submenu=controls;
    item(controls,@"Pause",@selector(pause:),@"p",self);
    item(controls,@"Ton",@selector(toggleSound:),@"m",self);
    item(controls,@"HD-Modus",@selector(toggleHD:),@"g",self);
    item(controls,@"Spielstände im Finder",@selector(showSaves:),@"",self);
    [controls addItem:NSMenuItem.separatorItem];
    NSMenuItem *full=item(controls,@"Vollbild",@selector(toggleFullScreen:),@"f",nil);
    full.keyEquivalentModifierMask=NSEventModifierFlagControl|NSEventModifierFlagCommand;
    gameMenu=[project copy];
    levels=[NSMutableArray array];
    [self addMixerToMenu:gameMenu];
    [self addMixerToMenu:controls];
    NSMenu *edit=[NSMenu new];
    [bar addItemWithTitle:@"Bearbeiten" action:nil keyEquivalent:@""].submenu=edit;
    item(edit,@"Kopieren",@selector(copy:),@"c",nil);
    item(edit,@"Einsetzen",@selector(paste:),@"v",nil);
    item(edit,@"Alles auswählen",@selector(selectAll:),@"a",nil);
    findManual=item(edit,@"Im Handbuch suchen",@selector(findInManual:),@"f",self);
    NSMenu *help=[NSMenu new];
    helpTitle=[bar addItemWithTitle:@"Hilfe" action:nil keyEquivalent:@""];
    helpTitle.submenu=help;
    manualItem=item(help,@"Handbuch",@selector(showManual:),[NSString stringWithFormat:@"%C",(unichar)NSF1FunctionKey],self);
    manualItem.keyEquivalentModifierMask=0;
    [gameMenu addItem:NSMenuItem.separatorItem];
    contextManual=item(gameMenu,@"Handbuch",@selector(showManual:),@"",self);
}
- (void)buildLauncher {
    launcher=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,594,314) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    launcher.title=@"Ports of Call";
    launcher.releasedWhenClosed=NO;
    launcher.delegate=self;
    [launcher center];
    NSView *body=launcher.contentView;
    // The title frame is independent of the graphics mode used in-game.
    cover=[[NSImageView alloc] initWithFrame:NSMakeRect(24,70,352,220)];
    cover.imageScaling=NSImageScaleProportionallyUpOrDown;
    cover.imageFrameStyle=NSImageFrameNone;
    cover.wantsLayer=YES;
    cover.layer.cornerRadius=9;
    cover.layer.masksToBounds=YES;
    cover.image=NSApp.applicationIconImage;
    [body addSubview:cover];
    [body addSubview:label(@"Ports of Call",NSMakeRect(400,260,175,30),22,NSFontWeightBold)];
    gameVersion=label(@"",NSMakeRect(401,236,175,20),14,NSFontWeightRegular);
    [body addSubview:gameVersion];
    NSTextField *version=label([NSString stringWithFormat:@"App-Version %@",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]],NSMakeRect(401,216,169,18),12,NSFontWeightRegular);
    version.textColor=NSColor.secondaryLabelColor;
    appVersion=version;
    [body addSubview:version];

    mode=[NSSegmentedControl segmentedControlWithLabels:@[@"Classic",@"HD"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changeMode:)];
    mode.frame=NSMakeRect(398,169,174,29);
    mode.selectedSegment=[settings() boolForKey:@"hd"];
    [body addSubview:mode];
    language=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(397,133,176,29)];
    [language addItemsWithTitles:languageNames()];
    NSInteger chosen=[settings() integerForKey:@"language"];
    [language selectItemAtIndex:(NSUInteger)chosen<languageNames().count?chosen:0];
    language.target=self;
    language.action=@selector(changeLanguage:);
    [body addSubview:language];
    sound=[NSButton checkboxWithTitle:@"Ton" target:self action:@selector(changeSettings:)];
    sound.frame=NSMakeRect(401,98,169,23);
    sound.state=[settings() boolForKey:@"sound"];
    fullscreen=[NSButton checkboxWithTitle:@"Vollbild" target:self action:@selector(changeSettings:)];
    fullscreen.frame=NSMakeRect(401,70,169,23);
    fullscreen.state=[settings() boolForKey:@"full"];
    [body addSubview:sound];[body addSubview:fullscreen];

    manualButton=button(@"Handbuch",self,@selector(showManual:),NSMakeRect(19,15,126,35));
    [body addSubview:manualButton];
    hint=label(@"",NSMakeRect(155,22,230,20),13,NSFontWeightRegular);
    hint.textColor=NSColor.secondaryLabelColor;
    [body addSubview:hint];
    NSButton *start=button(@"Spielen",self,@selector(start:),NSMakeRect(398,15,174,35));
    start.keyEquivalent=@"\r";
    [body addSubview:start];
    playButton=start;
    [self updateManualTitles];
    [self updateMix];
    for(NSString *notification in @[GCControllerDidConnectNotification,GCControllerDidDisconnectNotification]){
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateController:) name:notification object:nil];
    }
}
- (void)updateController:(NSNotification *)note {
    buttons=0;
    if(game&&game->buttons)setMouse(game,game->x,game->y,0);
}
- (void)changeSettings:(id)sender {
    [settings() setBool:sound.state forKey:@"sound"];
    [settings() setBool:fullscreen.state forKey:@"full"];
    [self updateMix];
}
- (void)changeLanguage:(id)sender {
    [settings() setInteger:language.indexOfSelectedItem forKey:@"language"];
    [self updateManualTitles];
}
- (void)localizeMenu:(NSMenu *)menu {
    for(NSMenuItem *entry in menu.itemArray){
        if(entry.isSeparatorItem)continue;
        NSString *key=[menuKeys objectForKey:entry];
        if(!key){key=entry.title;[menuKeys setObject:key forKey:entry];}
        if(![appText(key) isEqualToString:key]||![key isEqualToString:entry.title])
            entry.title=appText(key);
        if(entry.submenu)[self localizeMenu:entry.submenu];
    }
}
- (void)updateManualTitles {
    selectLanguage(language.indexOfSelectedItem);
    if(!menuKeys)menuKeys=[NSMapTable weakToStrongObjectsMapTable];
    [self localizeMenu:NSApp.mainMenu];
    [self localizeMenu:gameMenu];
    for(VolumeRow *row in levels){
        NSString *name=appText(row.slider.tag?@"Effekte":@"Musik");
        [(NSTextField *)row.subviews.firstObject setStringValue:name];
        row.slider.accessibilityLabel=[NSString stringWithFormat:@"%@ – %@",name,appText(@"Lautstärke")];
    }
    gameVersion.stringValue=[appText(@"Spielversion") stringByAppendingString:@" 1.1"];
    appVersion.stringValue=[NSString stringWithFormat:@"%@ %@",appText(@"App-Version"),[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@""];
    playButton.title=appText(@"Spielen");
    sound.title=appText(@"Ton");
    fullscreen.title=appText(@"Vollbild");
    language.accessibilityLabel=appText(@"Sprache");
    manualButton.title=manualItem.title=contextManual.title=appText(@"Handbuch");
    hint.stringValue=[@"⌘G  HD / Classic     ·     F1  " stringByAppendingString:appText(@"Hilfe")];
    helpTitle.title=appText(@"Hilfe");
    findManual.title=appText(@"Im Handbuch suchen");
    if(reader)[self syncManual];
}
- (void)syncManual {
    NSString *script=[NSString stringWithFormat:@"if(typeof setLanguage==='function' && lang!==%ld)setLanguage(%ld)",(long)language.indexOfSelectedItem,(long)language.indexOfSelectedItem];
    [reader evaluateJavaScript:script completionHandler:nil];
}
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if(webView==reader)[self syncManual];
}
- (void)showManual:(id)sender {
    if(!manualWindow){
        NSURL *url=[NSBundle.mainBundle URLForResource:@"index" withExtension:@"html" subdirectory:@"Manual"];
        if(!url){[self error:appText(@"Handbuch fehlt.")];return;}

        manualWindow=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1000,740)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        manualWindow.releasedWhenClosed=NO;
        manualWindow.delegate=self;
        manualWindow.collectionBehavior=NSWindowCollectionBehaviorFullScreenAuxiliary;
        manualWindow.title=[@"Ports of Call · " stringByAppendingString:appText(@"Handbuch")];
        manualWindow.contentMinSize=NSMakeSize(680,440);
        NSRect screen=(window.screen?:launcher.screen?:NSScreen.mainScreen).visibleFrame;
        [manualWindow setContentSize:NSMakeSize(MIN(1000,screen.size.width-40),MIN(740,screen.size.height-64))];
        [manualWindow center];
        WKWebViewConfiguration *config=[WKWebViewConfiguration new];
        config.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
        reader=[[WKWebView alloc] initWithFrame:manualWindow.contentView.bounds configuration:config];
        reader.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        manualWindow.contentView=reader;
        [manualWindow bind:NSTitleBinding toObject:reader withKeyPath:@"title" options:nil];
        NSURLComponents *source=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        reader.navigationDelegate=self;
        source.fragment=[@"app-" stringByAppendingString:languageCode()];
        [reader loadFileURL:source.URL allowingReadAccessToURL:url];
    }
    if(game&&window.isKeyWindow){
        keepPaused=paused;
        [self setPaused:YES];
    }
    [manualWindow makeKeyAndOrderFront:nil];
    [manualWindow makeFirstResponder:reader];
}
- (void)findInManual:(id)sender {
    [reader evaluateJavaScript:@"findText()" completionHandler:nil];
}
- (void)changeMode:(id)sender {
    BOOL hd=mode.selectedSegment==1;
    if(!smoking)[settings() setBool:hd forKey:@"hd"];
    if(!game)return;
    view.display.hd=hd;
    [window invalidateCursorRectsForView:view];
    [view.display present:game];
}
- (void)toggleHD:(id)sender {
    mode.selectedSegment=1-mode.selectedSegment;
    [self changeMode:mode];
}
- (void)toggleSound:(id)sender{sound.state=!sound.state;[self changeSettings:sound];}
- (void)showSaves:(id)sender {
    if(saveFolder)[NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:saveFolder]];
}
- (void)showLauncher:(id)sender {
    if(game)[self setPaused:YES];
    [launcher makeKeyAndOrderFront:nil];
}
- (void)project:(NSMenuItem *)sender {
    if(!game)return;
    int index=(int)sender.tag;
    // The first manual save after resuming must get its own filename.
    if(index==3 && POCLoadedAutosave(game))index=4;
    menuCommand(game,index);
}
- (BOOL)validateMenuItem:(NSMenuItem *)sender {
    if(sender.action==@selector(findInManual:))return manualWindow.isKeyWindow;
    if(sender.action==@selector(project:))return game&&game->menu&&!paused&&!game->requestPending&&(game->menuEnabled&(1u<<sender.tag));
    if(sender.action==@selector(pause:)){sender.title=appText(paused?@"Fortsetzen":@"Pause");return game!=NULL&&!manualWindow.isKeyWindow;}
    if(sender.action==@selector(toggleHD:)){sender.state=mode.selectedSegment==1;return YES;}
    if(sender.action==@selector(toggleSound:)){sender.state=sound.state;return YES;}
    if(sender.action==@selector(toggleMute:)){
        sender.state=[settings() boolForKey:sender.tag?@"effectsMuted":@"musicMuted"];
        return YES;
    }
    if(sender.action==@selector(showSaves:))return saveFolder!=nil;
    return YES;
}
#ifdef POC_WRAPPER
- (NSURL *)gameDirectory:(NSString *)support {
    NSURL *directory = [NSURL fileURLWithPath:[support stringByAppendingPathComponent:@"Ports of Call"]
                                 isDirectory:YES];
    NSURL *source = nil;
    if (smoking) {
        NSString *root = NSProcessInfo.processInfo.environment[@"POC_TEST_ROOT"];
        if (!root.length) return nil;
        directory = [NSURL fileURLWithPath:root isDirectory:YES];
        NSString *input = NSProcessInfo.processInfo.environment[@"POC_TEST_INPUT"];
        if (input.length) source = [NSURL fileURLWithPath:input];
    }
    NSError *error = nil;
    if (POCPrepareGame(directory, &error)) return directory;
    if (error) {
        [self error:error.localizedDescription];
        return nil;
    }
    if (!smoking) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.title = appText(@"Amiga-Diskette auswählen");
        panel.message = appText(@"Wähle deine Amiga-Diskette als ADF, als ZIP mit ADF oder als entpackten Spielordner.");
        panel.prompt = appText(@"Importieren");
        panel.canChooseDirectories = YES;
        panel.canChooseFiles = YES;
        panel.allowsMultipleSelection = NO;
        if ([panel runModal] != NSModalResponseOK) return nil;
        source = panel.URL;
    }
    if (source && POCImportGame(source, directory, &error)) return directory;
    [self error:error.localizedDescription ?: appText(@"Keine passende Amiga-Diskette gefunden. Prüfe die Spielversion und ob alle Dateien vollständig sind.")];
    return nil;
}
#endif
- (void)start:(id)sender {
    if(game){[launcher orderOut:nil];[window makeKeyAndOrderFront:nil];[self setPaused:NO];return;}
    NSError *error=nil;
    Display *display=[[Display alloc] initWithError:&error];
    if(!display){[self error:error.localizedDescription ?: @"Die Metal-Grafik konnte nicht initialisiert werden."];return;}
    NSString *support=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    saveFolder=[support stringByAppendingPathComponent:@"Ports of Call/Games"];
    if(smoking)saveFolder=[NSTemporaryDirectory() stringByAppendingPathComponent:@"PortsOfCall-Smoke"];
#ifdef TEST_SHUTDOWN
    if(smoking)saveFolder=NSProcessInfo.processInfo.environment[@"POC_TEST_SAVES"] ?: saveFolder;
#endif
    if(![NSFileManager.defaultManager createDirectoryAtPath:saveFolder withIntermediateDirectories:YES attributes:nil error:&error]){
        [self error:error.localizedDescription];return;
    }
    NSString *resources = NSBundle.mainBundle.resourcePath;
#ifdef POC_WRAPPER
    NSURL *directory = [self gameDirectory:support];
    if (!directory) {
        if (smoking) exit(1);
        return;
    }
    resources = directory.path;
#endif
    checkpoint=nil;
    game=calloc(1,sizeof(Game));
    initGame(game,resources.fileSystemRepresentation,saveFolder.fileSystemRepresentation);
    if (game->cpu.fault[0]) {
        NSString *message = [NSString stringWithUTF8String:game->cpu.fault];
        disposeGame(game);
        free(game);
        game = NULL;
        [self error:message];
        return;
    }
    NSArray *args=NSProcessInfo.processInfo.arguments;
    if(smoking){
        mode.selectedSegment=![args containsObject:@"--classic"];
        selectLanguage([args containsObject:@"--en"]?1:0);
        if(![args containsObject:@"--en"])useGerman(game);
    }else if(language.indexOfSelectedItem==0)useGerman(game);
    language.enabled=NO;
    display.hd=mode.selectedSegment==1;
    window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,960,600) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO;window.delegate=self;
    window.title=@"Ports of Call";
    window.contentMinSize=NSMakeSize(320,200);
    window.acceptsMouseMovedEvents=YES;
    window.collectionBehavior=NSWindowCollectionBehaviorFullScreenPrimary;
    view=[[PortView alloc] initWithFrame:window.contentView.bounds];
    view.display=display;view.game=game;view.gameMenu=gameMenu;
    view.wantsLayer=YES;view.layer=display.layer;
    window.contentView=view;
    [window center];
    [launcher orderOut:nil];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:view];
    [view layout];
    [self startAudio];
    accumulated=0;restX=restY=0;buttons=0;wasPointer=NO;
    if(fullscreen.state&&!smoking)[window toggleFullScreen:nil];
    lastTime=CACurrentMediaTime();
    timer=[NSTimer timerWithTimeInterval:0.01 target:self selector:@selector(frame:) userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    if(smoking)fprintf(stderr,"game %ld\n",(long)window.windowNumber);
#ifdef TEST_SHUTDOWN
    if(smoking)[self performSelector:@selector(testShutdown) withObject:nil afterDelay:0.6];
#endif
}
#ifdef TEST_SHUTDOWN
- (void)testShutdown {
    if(!game || !game->frame)exit(2);
    Game *before=game;
    uint32_t pc=game->cpu.pc;
    BOOL hd=view.display.hd;
    [self toggleHD:nil];
    if(view.display.hd==hd||game!=before||game->cpu.pc!=pc)exit(8);
    [self toggleHD:nil];
    if(view.display.hd!=hd||game!=before||game->cpu.pc!=pc)exit(9);
    NSString *command=NSProcessInfo.processInfo.arguments.lastObject;
    if(![command isEqualToString:@"--intro"]){
        while(game->frame<600 && !game->cpu.fault[0])[self advanceGame];
        const unsigned ids[]={301,30406,30401};
        for(int i=0;i<3;i++){
            Machine *m=&game->cpu;
            for(uint32_t p=L(WINDOW+62);p;p=L(p))if(W(p+38)==ids[i]){
                setMouse(game,sx(p+4)+2,sx(p+6)+2,1);
                setMouse(game,sx(p+4)+2,sx(p+6)+2,0);
                break;
            }
            for(int k=0;k<15;k++)[self advanceGame];
        }
        uint32_t current=game->cpu.pc;
        BOOL activeMode=view.display.hd;
        [self toggleHD:nil];[self toggleHD:nil];
        if(game->cpu.pc!=current||view.display.hd!=activeMode)exit(10);
        if(!checkpoint)exit(11);
    }
    if([command isEqualToString:@"--close"] || [command isEqualToString:@"--intro"]){
        if([command isEqualToString:@"--close"]){
            if(!POCLoadedAutosave(game))exit(12);
            setMouse(game,30,180,1);
            setMouse(game,30,180,0);
            for(int i=0;i<470;i++)[self advanceGame];
            if(POCCheckpoint(game) || !checkpoint)exit(13);
        }
        [window performClose:nil];
        if(game||!launcher.isVisible)exit(3);
        [launcher performClose:nil];
    }else if([command isEqualToString:@"--project"]){
        for(int accept=0;accept<=1;accept++){
            menuCommand(game,8);
            for(int i=0;i<50&&!game->requestPending;i++)[self advanceGame];
            if(!game->requestPending)exit(4);
            [self answerRequest:accept];
            if((checkpoint==nil)!=accept)exit(14);
            [self advanceGame];
        }
        for(int i=0;i<1200&&!game->ended&&!game->cpu.fault[0];i++){
            if(game->frame%10==0)confirm(game);
            [self advanceGame];
        }
        if(!game->ended){fprintf(stderr,"project pc=%x fault=%s\n",game->cpu.pc,game->cpu.fault);exit(5);}
        [window close];
        if(game||!launcher.isVisible)exit(6);
        [launcher performClose:nil];
    }else{
        [self setPaused:YES];
        NSEvent *event=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:window.windowNumber context:nil characters:@"q" charactersIgnoringModifiers:@"q" isARepeat:NO keyCode:12];
        [NSApp sendEvent:event];
        exit(7);
    }
}
#endif
- (void)error:(NSString *)message {
    NSLog(@"%@",message);
    if(smoking)exit(1);
    NSAlert *alert=[NSAlert new];alert.messageText=message;[alert runModal];
}
- (void)startAudio {
    engine=[AVAudioEngine new];
    speaker=[AVAudioPlayerNode new];
    format=[[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channels:1];
    [engine attachNode:speaker];
    [engine connect:speaker to:engine.mainMixerNode format:format];
    soundtrack=[[POCSoundtrack alloc] initWithResources:POCMediaRoot() engine:engine];
    [self updateMix];
    NSError *error=nil;
    if([engine startAndReturnError:&error])[speaker play];
    else NSLog(@"%@",error.localizedDescription);
}
- (void)setPaused:(BOOL)value {
    if(!game)return;
    paused=value;view.paused=value;
    soundtrack.paused=value;
    if(paused){
        if(game->buttons)setMouse(game,game->x,game->y,0);
        [speaker pause];
    }else [speaker play];
    lastTime=CACurrentMediaTime();
    window.title=paused?[@"Ports of Call   ·   " stringByAppendingString:appText(@"Pause")]:@"Ports of Call";
    [window invalidateCursorRectsForView:view];
}
- (void)pause:(id)sender {[self setPaused:!paused];}
- (void)windowDidResignKey:(NSNotification *)note {
    if(note.object==window&&game&&!smoking&&!game->requestPending)[self setPaused:YES];
}
- (void)windowDidBecomeKey:(NSNotification *)note {
    if(note.object==window&&game&&paused&&!launcher.isVisible){
        if(!keepPaused)[self setPaused:NO];
        keepPaused=NO;
    }
}
// A dialog or a manoeuvre can temporarily disable Save. Keep the last
// valid checkpoint alive through that phase and the original exit sequence.
- (void)advanceGame {
    tick(game);
    [soundtrack advance:game];
    NSData *current=POCCheckpoint(game);
    if(current)checkpoint=current;
}
- (BOOL)saveBeforeExit {
    while(checkpoint){
        NSError *error=nil;
        if(POCWriteAutosave(checkpoint,saveFolder,&error))break;
        if(smoking){[self error:error.localizedDescription];return NO;}
        NSAlert *alert=[NSAlert new];
        alert.messageText=appText(@"Der Spielstand konnte nicht automatisch gespeichert werden.");
        alert.informativeText=error.localizedDescription;
        [alert addButtonWithTitle:appText(@"Zurück zum Spiel")];
        [alert addButtonWithTitle:appText(@"Erneut versuchen")];
        [alert addButtonWithTitle:appText(@"Ohne Speichern beenden")];
        NSModalResponse choice=[alert runModal];
        if(choice==NSAlertThirdButtonReturn)break;
        if(choice!=NSAlertSecondButtonReturn)return NO;
    }
    checkpoint=nil;
    return YES;
}
- (void)answerRequest:(BOOL)accepted {
    // All three original quit confirmations use this Intuition requester.
    if(accepted && game->request==localized(game,0x1078c))accepted=[self saveBeforeExit];
    respond(game,accepted);
}
- (BOOL)windowShouldClose:(NSWindow *)sender {
    return sender!=window || [self saveBeforeExit];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    return [self saveBeforeExit] ? NSTerminateNow : NSTerminateCancel;
}
- (void)stopGame {
    Game *session=game;
    if(!session)return;
    game=NULL;
    checkpoint=nil;
    view.game=NULL;
    [timer invalidate];
    timer=nil;
    [soundtrack stop];
    soundtrack=nil;
    [speaker stop];
    [engine stop];
    speaker=nil;
    engine=nil;
    format=nil;
    language.enabled=YES;
    disposeGame(session);
    free(session);
    paused=keepPaused=NO;
}
- (void)windowWillClose:(NSNotification *)note {
    if(terminating)return;
    if(note.object==window){
        [self stopGame];
        view=nil;
        window=nil;
        [launcher makeKeyAndOrderFront:nil];
    }else if(note.object==manualWindow){
        if(manualWindow.isKeyWindow)[(launcher.isVisible?launcher:window) makeKeyAndOrderFront:nil];
    }else if(note.object==launcher){
        if(!game)[NSApp terminate:nil];
        else {[window makeKeyAndOrderFront:nil];[self setPaused:NO];}
    }
}
- (void)pollController {
    GCExtendedGamepad *pad=GCController.controllers.firstObject.extendedGamepad;
    if(!pad)return;
    float x=pad.leftThumbstick.xAxis.value,y=pad.leftThumbstick.yAxis.value;
    if(pad.dpad.xAxis.value||pad.dpad.yAxis.value){x=pad.dpad.xAxis.value;y=pad.dpad.yAxis.value;}
    double length=hypot(x,y),dead=controllerDeadZone;
    if(length>dead&&!paused){
        double speed=4.5*controllerSensitivity*(length-dead)/(1-dead)/length;
        restX+=x*speed;restY-=y*speed;
        int dx=trunc(restX),dy=trunc(restY);
        restX-=dx;restY-=dy;
        setMouse(game,MAX(0,MIN(319,game->x+dx)),MAX(0,MIN(199,game->y+dy)),game->buttons);
    }
    int next=pad.buttonA.pressed|pad.buttonB.pressed<<1|pad.buttonX.pressed<<2|pad.buttonY.pressed<<3|pad.buttonMenu.pressed<<4;
    for(int i=0;i<5;i++){
        if(!((buttons^next)&(1<<i)))continue;
        int action=controllerBindings[i];
        BOOL down=(next&(1<<i))!=0;
        if(action==5&&down){[self pause:nil];continue;}
        if(paused)continue;
        if(action==1)setMouse(game,game->x,game->y,down);
        if(!down)continue;
        if(action==2){
            [gameMenu popUpMenuPositioningItem:nil atLocation:NSMakePoint(view.bounds.size.width/2,view.bounds.size.height/2) inView:view];
        }
        if(action==3)confirm(game);
        if(action==4)key(game,0x45,0);
    }
    buttons=next;
}
- (void)frame:(NSTimer *)sender {
    if(!game)return;
    if(game->requestPending||launcher.isVisible||manualWindow.isKeyWindow)return;
    [self pollController];
    if(!game||paused)return;
    NSTimeInterval now=CACurrentMediaTime();
    accumulated+=MIN(0.1,now-lastTime);lastTime=now;
    if(accumulated<0.02)return;
    while(accumulated>=0.02){
        accumulated-=0.02;
        [self advanceGame];
        if(game->requestPending){
            NSAlert *alert=[NSAlert new];
            Machine *m=&game->cpu;
            alert.messageText=gameText([NSString stringWithCString:str(game->request) encoding:NSISOLatin1StringEncoding]) ?: @"Ports of Call";
            [alert addButtonWithTitle:gameText([NSString stringWithCString:str(game->requestYes) encoding:NSISOLatin1StringEncoding]) ?: @"Ja"];
            [alert addButtonWithTitle:gameText([NSString stringWithCString:str(game->requestNo) encoding:NSISOLatin1StringEncoding]) ?: @"Nein"];
            Game *session=game;
            NSModalResponse result=[alert runModal];
            if(game!=session)return;
            [self answerRequest:result==NSAlertFirstButtonReturn];
        }
        if(game->cpu.fault[0]){[self setPaused:YES];[self error:[NSString stringWithUTF8String:game->cpu.fault]];return;}
        if(game->ended){[window performClose:nil];return;}
        if(engine.running){
            AVAudioPCMBuffer *buffer=[[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:960];
            buffer.frameLength=960;
            memcpy(buffer.floatChannelData[0],game->samples,sizeof(game->samples));
            [speaker scheduleBuffer:buffer completionHandler:nil];
        }
    }
    BOOL pointer=game->pointer!=0&&game->pointerHeight>1;
    if(wasPointer!=pointer){wasPointer=pointer;[window invalidateCursorRectsForView:view];}
    if([view.display present:game]&&smoking&&++smokeFrames>=610){
        fprintf(stderr,"Metal: %u frames. Game: %u. Audio: %d.\n",smokeFrames,game->frame,engine.running);
        [timer invalidate];
        [soundtrack stop];[speaker stop];[engine stop];
        exit(game->cpu.fault[0]?1:0);
    }
}
- (void)applicationWillTerminate:(NSNotification *)note {
    terminating=YES;
    [self stopGame];
}
@end

int main(int argc,const char *argv[]){
    @autoreleasepool {
        NSApplication *application=NSApplication.sharedApplication;
        [application setActivationPolicy:NSApplicationActivationPolicyRegular];
        App *delegate=[App new];
        application.delegate=delegate;
        [application run];
    }
    return 0;
}
