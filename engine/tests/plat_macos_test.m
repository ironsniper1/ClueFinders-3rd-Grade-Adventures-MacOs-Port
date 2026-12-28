/* Checks plat_macos.m without the game: posts Cocoa events and compares what plat_poll returns, reads back the
 * presented picture, and counts audio callbacks. Opens a window for about a second. Run with `make test-macos`. */
#import <Cocoa/Cocoa.h>
#include "platform.h"
#include "common.h"
#include <stdatomic.h>
#include <string.h>
#include <unistd.h>

static int bad;
#define CHECK(c) do { if (!(c)) { bad++; printf("FAILED line %d: %s\n", __LINE__, #c); } } while (0)

static NSWindow *win;
static int next(PlatEvent *e, int type) {               /* the next event of a type (the real mouse may add moves) */
    for (int i = 0; i < 50; i++) { while (plat_poll(e)) if (e->type == type) return 1; plat_sleep(2); }
    return 0;
}
static void mouse(NSEventType t, double x, double y, int clicks) {      /* x, y from the top left of the view */
    [NSApp postEvent:[NSEvent mouseEventWithType:t location:NSMakePoint(x, win.contentView.bounds.size.height - y) modifierFlags:0
        timestamp:0 windowNumber:win.windowNumber context:nil eventNumber:0 clickCount:clicks pressure:1] atStart:NO];
}
static void key(NSString *chars, NSString *plain, unsigned short code, NSEventModifierFlags mods) {
    [NSApp postEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
        windowNumber:win.windowNumber context:nil characters:chars charactersIgnoringModifiers:plain isARepeat:NO keyCode:code] atStart:NO];
}

static atomic_int frames_mixed;
static void tone(int16_t *out, int frames, void *user) { (void)user; memset(out, 0, (size_t)frames * 4); frames_mixed += frames; }

int main(int argc, char **argv) {
    alarm(30);                                          /* never hang a test run */
    @autoreleasepool {
        CHECK(plat_init(argc, argv, 640, 480, "platform test") == 0);
        win = NSApp.windows.firstObject;
        PlatEvent e;

        /* picture: exact colours, right way up */
        static uint8_t fb[640 * 480]; uint8_t pal[768] = { 0 };
        pal[3] = 255; pal[7] = 128; pal[11] = 64;       /* 1 red, 2 green, 3 blue */
        for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) fb[y * 640 + x] = y < 240 ? (x < 320 ? 1 : 2) : 3;
        plat_present(fb, pal);
        CGImageRef img = (__bridge CGImageRef)win.contentView.layer.contents;
        CHECK(img && CGImageGetWidth(img) == 640 && CGImageGetHeight(img) == 480);
        NSData *d = CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(img)));
        const uint8_t *p = d.bytes, *r = p + 639 * 4, *b = p + 479 * 640 * 4;
        CHECK(p[0] == 255 && p[1] == 0 && p[2] == 0);
        CHECK(r[0] == 0 && r[1] == 128 && r[2] == 0);
        CHECK(b[0] == 0 && b[1] == 0 && b[2] == 64);

        /* mouse: scaled, letterboxed, clamped */
        [win setContentSize:NSMakeSize(1000, 480)];     /* 180 points of black on each side */
        mouse(NSEventTypeLeftMouseDown, 180 + 100.5, 50.5, 1);
        CHECK(next(&e, EV_MOUSE_DOWN) && e.x == 100 && e.y == 50 && e.button == 1);
        mouse(NSEventTypeLeftMouseUp, 10, 479.5, 1);
        CHECK(next(&e, EV_MOUSE_UP) && e.x == 0 && e.y == 479);
        [win setContentSize:NSMakeSize(960, 720)];
        mouse(NSEventTypeLeftMouseDown, 930.5, 690.5, 2);    /* not at the edge: there AppKit starts a window resize */
        CHECK(next(&e, EV_MOUSE_DOWN) && e.x == 620 && e.y == 460 && e.button == 2);
        mouse(NSEventTypeLeftMouseUp, 480.5, 360.5, 2);
        CHECK(next(&e, EV_MOUSE_UP) && e.x == 320 && e.y == 240);

        /* keys: virtual-key numbers and Windows-1252 characters */
        key(@"s", @"s", 1, 0);
        CHECK(next(&e, EV_KEY_DOWN) && e.key == 'S'); CHECK(next(&e, EV_CHAR) && e.key == 's');
        key(@"\x11", @"q", 12, NSEventModifierFlagControl);
        CHECK(next(&e, EV_KEY_DOWN) && e.key == 'Q'); CHECK(next(&e, EV_CHAR) && e.key == 17);
        key(@"\x7f", @"\x7f", 51, 0);
        CHECK(next(&e, EV_KEY_DOWN) && e.key == KEY_BACK); CHECK(next(&e, EV_CHAR) && e.key == 8);
        key(@"\r", @"\r", 36, 0);
        CHECK(next(&e, EV_KEY_DOWN) && e.key == KEY_ENTER); CHECK(next(&e, EV_CHAR) && e.key == 13);
        key(@"\x1b", @"\x1b", 53, 0);
        CHECK(next(&e, EV_KEY_DOWN) && e.key == KEY_ESC); CHECK(next(&e, EV_CHAR) && e.key == 27);
        key(@"\u00e9", @"e", 14, NSEventModifierFlagOption);
        CHECK(next(&e, EV_CHAR) && e.key == 0xE9);
        key(@"%", @"%", 23, NSEventModifierFlagShift);  /* '%' is 37, which as a virtual key would be Left */
        CHECK(next(&e, EV_CHAR) && e.key == '%');
        unichar left = NSLeftArrowFunctionKey; NSString *ls = [NSString stringWithCharacters:&left length:1];
        key(ls, ls, 123, NSEventModifierFlagFunction);
        CHECK(next(&e, EV_KEY_DOWN) && e.key == KEY_LEFT); CHECK(!next(&e, EV_CHAR));

        /* quitting: Cmd-Q and the close button end the main loop, not the process */
        [NSApp terminate:nil]; CHECK(next(&e, EV_QUIT));
        [win performClose:nil]; CHECK(next(&e, EV_QUIT));

        uint32_t t = plat_ticks(); plat_sleep(50); t = plat_ticks() - t;
        CHECK(t >= 49 && t < 500);

        if (plat_audio_start(22050, tone, NULL) != 0) printf("no audio device: sound not checked\n");
        else {
            plat_audio_lock(1); plat_audio_lock(1); plat_audio_lock(0); plat_audio_lock(0);
            int m0 = frames_mixed; plat_sleep(500);
            int n = frames_mixed - m0;
            printf("audio: %d frames mixed in 500 ms (about 11025 expected)\n", n);
            CHECK(n > 5500 && n < 16500);
        }
        plat_shutdown();
    }
    printf(bad ? "%d checks failed\n" : "macOS platform: all checks passed\n", bad);
    return bad != 0;
}
