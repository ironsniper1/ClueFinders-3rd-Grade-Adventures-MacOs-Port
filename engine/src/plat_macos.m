/* macOS platform: a resizable Cocoa window showing the 640x480 8-bit frame (scaled, aspect kept), mouse and keys,
 * and AudioQueue sound. Needs only system frameworks (Cocoa, QuartzCore, AudioToolbox). macOS 10.13 or later.
 * The engine keeps its own main loop, so there is no [NSApp run]: plat_poll drains the event queue instead. */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#include "platform.h"
#include "common.h"
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

@interface CF3View : NSView
@end
@interface CF3Delegate : NSObject <NSApplicationDelegate, NSWindowDelegate>
@end

static NSWindow *wnd;
static CF3View *view;
static CF3Delegate *delegate;
static NSCursor *no_cursor;
static id<NSObject> activity;
static int W = SCREEN_W, H = SCREEN_H;
#define QN 256
static PlatEvent q[QN]; static int qh, qt;

static void push(PlatEvent e) { int n = (qt + 1) % QN; if (n != qh) { q[qt] = e; qt = n; } }
static void push_type(int type) { PlatEvent e; memset(&e, 0, sizeof e); e.type = type; push(e); }

/* ---------------- keys: the engine wants Windows virtual-key numbers, and characters in Windows-1252 ---------------- */
static int special_key(unsigned short code) {
    static const struct { unsigned short mac; int vk; } K[] = {
        { 51, KEY_BACK }, { 48, KEY_TAB }, { 36, KEY_ENTER }, { 76, KEY_ENTER }, { 53, KEY_ESC }, { 49, KEY_SPACE },
        { 116, 33 }, { 121, 34 }, { 119, 35 }, { 115, 36 },              /* PageUp, PageDown, End, Home */
        { 123, KEY_LEFT }, { 126, KEY_UP }, { 124, KEY_RIGHT }, { 125, KEY_DOWN }, { 114, 45 }, { 117, KEY_DELETE },
        { 122, 112 }, { 120, 113 }, { 99, 114 }, { 118, 115 }, { 96, 116 }, { 97, 117 },      /* F1..F12 */
        { 98, 118 }, { 100, 119 }, { 101, 120 }, { 109, 121 }, { 103, 122 }, { 111, 123 } };
    for (size_t i = 0; i < sizeof K / sizeof *K; i++) if (K[i].mac == code) return K[i].vk;
    return 0;
}

static int virtual_key(NSEvent *ev) {
    int vk = special_key(ev.keyCode);
    if (vk) return vk;
    NSString *s = ev.charactersIgnoringModifiers;
    unichar c = s.length ? [s characterAtIndex:0] : 0;
    if (c >= 'a' && c <= 'z') return c - 32;
    return (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ? c : 0;     /* punctuation arrives as EV_CHAR only */
}

static void push_key(NSEvent *ev, int type) {
    PlatEvent e; memset(&e, 0, sizeof e);
    e.type = type; e.key = virtual_key(ev);
    if (e.key) push(e);
}

/* ---------------- the view ---------------- */
@implementation CF3View
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)ev { return YES; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:no_cursor]; }     /* the engine draws its own */

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas.copy) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseMoved | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil]];
}

/* The layer shows the frame with kCAGravityResizeAspect; this is the inverse of that. Points outside clamp to the
 * edge, so a drag that leaves the window keeps working. */
- (void)push:(int)type button:(int)button event:(NSEvent *)ev {
    NSPoint p = [self convertPoint:ev.locationInWindow fromView:nil];
    CGFloat cw = self.bounds.size.width, ch = self.bounds.size.height;
    CGFloat s = MIN(cw / W, ch / H);
    if (s <= 0) return;
    PlatEvent e; memset(&e, 0, sizeof e);
    e.type = type; e.button = button;
    e.x = (int)MAX(0, MIN(W - 1, floor((p.x - (cw - W * s) / 2) / s)));
    e.y = (int)MAX(0, MIN(H - 1, floor((p.y - (ch - H * s) / 2) / s)));
    push(e);
}
- (void)mouseMoved:(NSEvent *)ev { [self push:EV_MOUSE_MOVE button:0 event:ev]; }
- (void)mouseDragged:(NSEvent *)ev { [self push:EV_MOUSE_MOVE button:0 event:ev]; }
- (void)mouseDown:(NSEvent *)ev { [self push:EV_MOUSE_DOWN button:ev.clickCount == 2 ? 2 : 1 event:ev]; }
- (void)mouseUp:(NSEvent *)ev { [self push:EV_MOUSE_UP button:1 event:ev]; }

- (void)keyDown:(NSEvent *)ev {
    if (ev.modifierFlags & NSEventModifierFlagCommand) return;
    push_key(ev, EV_KEY_DOWN);
    PlatEvent e; memset(&e, 0, sizeof e);
    e.type = EV_CHAR;
    int vk = special_key(ev.keyCode);
    if (vk == KEY_BACK || vk == KEY_TAB || vk == KEY_ENTER || vk == KEY_ESC) { e.key = vk; push(e); return; }
    if (vk && vk != KEY_SPACE) return;                                   /* arrows, F keys: no character */
    NSData *d = [ev.characters dataUsingEncoding:NSWindowsCP1252StringEncoding];     /* nil if it has no such character */
    const uint8_t *b = d.bytes;
    for (NSUInteger i = 0; i < d.length; i++) { e.key = b[i]; push(e); }
}
- (void)keyUp:(NSEvent *)ev { push_key(ev, EV_KEY_UP); }
@end

/* Closing the window and Cmd-Q both ask the main loop to stop, so it can shut down in order. */
@implementation CF3Delegate
- (BOOL)windowShouldClose:(NSWindow *)w { push_type(EV_QUIT); return NO; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app { push_type(EV_QUIT); return NSTerminateCancel; }
@end

/* ---------------- the application ---------------- */
static void add_item(NSMenu *m, NSString *title, SEL action, NSString *key, NSEventModifierFlags mods) {
    NSMenuItem *i = [m addItemWithTitle:title action:action keyEquivalent:key];
    i.keyEquivalentModifierMask = mods;
}

static void app_start(void) {
    static int done;
    if (done) return;
    done = 1;
    [NSApplication sharedApplication];
    NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
    delegate = [CF3Delegate new];
    NSApp.delegate = delegate;

    const NSEventModifierFlags cmd = NSEventModifierFlagCommand;
    NSMenu *bar = [NSMenu new], *app = [NSMenu new], *win = [[NSMenu alloc] initWithTitle:@"Window"];
    add_item(app, @"About ClueFinders 3", @selector(orderFrontStandardAboutPanel:), @"", 0);
    [app addItem:NSMenuItem.separatorItem];
    add_item(app, @"Hide ClueFinders 3", @selector(hide:), @"h", cmd);
    add_item(app, @"Hide Others", @selector(hideOtherApplications:), @"h", cmd | NSEventModifierFlagOption);
    [app addItem:NSMenuItem.separatorItem];
    add_item(app, @"Quit ClueFinders 3", @selector(terminate:), @"q", cmd);
    add_item(win, @"Minimize", @selector(performMiniaturize:), @"m", cmd);
    add_item(win, @"Enter Full Screen", @selector(toggleFullScreen:), @"f", cmd | NSEventModifierFlagControl);
    [bar addItemWithTitle:@"" action:nil keyEquivalent:@""].submenu = app;
    [bar addItemWithTitle:@"Window" action:nil keyEquivalent:@""].submenu = win;
    NSApp.mainMenu = bar;
    NSApp.windowsMenu = win;
    [NSApp finishLaunching];
}

/* started as ClueFinders3.app, not as a bare command-line program */
static int in_bundle(void) { return NSBundle.mainBundle.bundleIdentifier != nil; }

int plat_find_data(int (*valid)(const char *root), char *out, size_t outsz) {
    if (!in_bundle()) return 0;
    @autoreleasepool {
        NSString *own = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"Game"];     /* make package */
        if (valid(own.fileSystemRepresentation)) { snprintf(out, outsz, "%s", own.fileSystemRepresentation); return 1; }
        NSString *const pref = @"DataFolder";
        NSUserDefaults *defs = NSUserDefaults.standardUserDefaults;
        NSString *saved = [defs stringForKey:pref];
        if (saved && valid(saved.fileSystemRepresentation)) { snprintf(out, outsz, "%s", saved.fileSystemRepresentation); return 1; }
        app_start();
        [NSApp activateIgnoringOtherApps:YES];
        NSString *msg = @"Choose the game folder: your copy of the ClueFinders 3rd Grade CD-ROM (the folder that holds Assets).";
        for (;;) {
            NSOpenPanel *p = [NSOpenPanel openPanel];
            p.canChooseDirectories = YES; p.canChooseFiles = NO;
            p.message = msg; p.prompt = @"Play";
            if ([p runModal] != NSModalResponseOK) exit(0);  /* the player changed their mind: no error */
            NSString *path = p.URL.path;
            if (valid(path.fileSystemRepresentation)) {
                [defs setObject:path forKey:pref];
                snprintf(out, outsz, "%s", path.fileSystemRepresentation);
                return 1;
            }
            msg = @"That folder has no Assets folder in it. Choose the folder the game's CD-ROM was copied to.";
        }
    }
}

void plat_default_save(char *out, size_t outsz) {
    if (!in_bundle()) return;                            /* a command-line run saves in the current folder */
    @autoreleasepool {
        if (!isatty(STDERR_FILENO)) {                    /* started from the Finder: keep the messages of the last run */
            NSString *log = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/ClueFinders3.log"];
            if (freopen(log.fileSystemRepresentation, "w", stderr)) setvbuf(stderr, NULL, _IONBF, 0);
        }
        NSURL *base = [NSFileManager.defaultManager URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask
                                                  appropriateForURL:nil create:YES error:NULL];
        NSURL *dir = [base URLByAppendingPathComponent:@"ClueFinders3" isDirectory:YES];
        if (dir && [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL])
            snprintf(out, outsz, "%s", dir.fileSystemRepresentation);
        else log_msg("can't create the save folder in Application Support");
    }
}

void plat_error(const char *msg) {
    if (!in_bundle() || isatty(STDERR_FILENO)) return;   /* from the Finder nobody sees stderr */
    @autoreleasepool {
        app_start();
        [NSApp activateIgnoringOtherApps:YES];
        NSAlert *a = [NSAlert new];
        a.messageText = @"ClueFinders 3 can't continue";
        a.informativeText = [NSString stringWithUTF8String:msg] ?: @"";
        [a runModal];
    }
}

int plat_init(int argc, char **argv, int w, int h, const char *title) {
    (void)argc; (void)argv;
    W = w; H = h;
    @autoreleasepool {
        app_start();
        if (!NSScreen.mainScreen) return -1;
        no_cursor = [[NSCursor alloc] initWithImage:[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] hotSpot:NSZeroPoint];

        /* start at 2x where the screen allows, else 1x; a Retina screen can also do 1.5x with whole pixels */
        CGFloat avail = NSScreen.mainScreen.visibleFrame.size.height - 40, scale = 1;
        if (avail >= h * 2) scale = 2;
        else if (avail >= h * 1.5 && NSScreen.mainScreen.backingScaleFactor >= 2) scale = 1.5;
        wnd = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, w * scale, h * scale)
            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        if (!wnd) return -1;
        wnd.releasedWhenClosed = NO;
        wnd.title = [NSString stringWithUTF8String:title];
        wnd.contentMinSize = NSMakeSize(w / 2, h / 2);
        wnd.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        wnd.tabbingMode = NSWindowTabbingModeDisallowed;
        wnd.delegate = delegate;

        view = [[CF3View alloc] initWithFrame:NSMakeRect(0, 0, w * scale, h * scale)];
        CALayer *l = [CALayer layer];
        l.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
        l.contentsGravity = kCAGravityResizeAspect;
        l.magnificationFilter = kCAFilterNearest;
        view.layer = l;                                  /* layer first, then wantsLayer: we own the layer's contents */
        view.wantsLayer = YES;
        wnd.contentView = view;
        [wnd makeFirstResponder:view];
        [wnd center];
        [wnd makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        /* App Nap would slow the main loop (and so the scripts) while the window is covered */
        activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep reason:@"Running the game"];
    }
    return 0;
}

uint32_t plat_ticks(void) {
    static mach_timebase_info_data_t tb; static uint64_t t0;
    if (!tb.denom) { mach_timebase_info(&tb); t0 = mach_absolute_time(); }
    return (uint32_t)((mach_absolute_time() - t0) * tb.numer / tb.denom / 1000000);
}

void plat_sleep(int ms) {
    if (ms <= 0) return;
    struct timespec t = { ms / 1000, (long)(ms % 1000) * 1000000 };
    nanosleep(&t, NULL);
}
int plat_running_headless(void) { return 0; }
void plat_set_cursor_visible(int v) { (void)v; }

int plat_poll(PlatEvent *ev) {
    @autoreleasepool {
        NSEvent *e;
        while ((e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES])) [NSApp sendEvent:e];
    }
    if (qh == qt) return 0;
    *ev = q[qh]; qh = (qh + 1) % QN;
    return 1;
}

void plat_present(const uint8_t *fb, const uint8_t pal[768]) {
    static uint8_t *last, last_pal[768];                 /* most frames repeat the one before: skip those */
    size_t n = (size_t)W * (size_t)H;
    if (last && !memcmp(last, fb, n) && !memcmp(last_pal, pal, 768)) return;
    if (!last) last = xmalloc(n);
    memcpy(last, fb, n); memcpy(last_pal, pal, 768);
    @autoreleasepool {
        NSMutableData *d = [NSMutableData dataWithLength:n * 4];
        uint8_t *o = d.mutableBytes;
        for (size_t i = 0; i < n; i++, o += 4) { const uint8_t *c = pal + fb[i] * 3; o[0] = c[0]; o[1] = c[1]; o[2] = c[2]; o[3] = 255; }
        CGDataProviderRef prov = CGDataProviderCreateWithCFData((__bridge CFDataRef)d);
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGImageRef img = CGImageCreate((size_t)W, (size_t)H, 8, 32, (size_t)W * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast, prov, NULL, false, kCGRenderingIntentDefault);
        [CATransaction begin];
        CATransaction.disableActions = YES;              /* no cross-fade between frames */
        view.layer.contents = (__bridge id)img;
        [CATransaction commit];
        [CATransaction flush];
        CGImageRelease(img); CGColorSpaceRelease(cs); CGDataProviderRelease(prov);
    }
}

/* ---------------- audio: an AudioQueue with 4 buffers of ~23 ms, filled on its own thread ---------------- */
#define ABUFS 4
#define AFRAMES 512
static AudioQueueRef aq;
static AudioCallback acb; static void *auser;
static pthread_mutex_t alock;

static void fill(void *u, AudioQueueRef aqr, AudioQueueBufferRef b) {
    (void)u;
    pthread_mutex_lock(&alock);
    acb(b->mAudioData, AFRAMES, auser);
    pthread_mutex_unlock(&alock);
    b->mAudioDataByteSize = AFRAMES * 4;
    AudioQueueEnqueueBuffer(aqr, b, 0, NULL);
}

int plat_audio_start(int rate, AudioCallback cb, void *user) {
    pthread_mutexattr_t at;                              /* recursive, like the Windows critical section */
    pthread_mutexattr_init(&at); pthread_mutexattr_settype(&at, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&alock, &at); pthread_mutexattr_destroy(&at);
    AudioStreamBasicDescription f; memset(&f, 0, sizeof f);
    f.mSampleRate = rate; f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    f.mChannelsPerFrame = 2; f.mBitsPerChannel = 16; f.mFramesPerPacket = 1; f.mBytesPerFrame = f.mBytesPerPacket = 4;
    if (AudioQueueNewOutput(&f, fill, NULL, NULL, NULL, 0, &aq) != noErr) { aq = NULL; return -1; }
    acb = cb; auser = user;
    OSStatus rc = noErr;
    for (int i = 0; i < ABUFS && rc == noErr; i++) {
        AudioQueueBufferRef b;
        rc = AudioQueueAllocateBuffer(aq, AFRAMES * 4, &b);
        if (rc == noErr) fill(NULL, aq, b);
    }
    if (rc == noErr) rc = AudioQueueStart(aq, NULL);
    if (rc != noErr) { AudioQueueDispose(aq, true); aq = NULL; acb = NULL; return -1; }     /* no output device */
    return 0;
}

void plat_audio_lock(int lock) { if (!acb) return; if (lock) pthread_mutex_lock(&alock); else pthread_mutex_unlock(&alock); }

void plat_shutdown(void) {
    @autoreleasepool {
        if (aq) { AudioQueueDispose(aq, true); aq = NULL; }
        if (activity) { [NSProcessInfo.processInfo endActivity:activity]; activity = nil; }
        [wnd orderOut:nil];
        wnd = nil; view = nil;
    }
}
