# CF3 engine (ClueFinders 3rd Grade). Build in WSL / Linux:
#   make headless   - test build: virtual clock, scripted input, PNG frames
#   make windows    - build/cf3.exe, a native 64-bit Windows program (mingw-w64)
# On macOS (Xcode command line tools):
#   make macos      - build/cf3, a native universal program (Apple silicon and Intel)
#   make app        - build/ClueFinders3.app, the same program to start from the Finder
#   make package GAME=<game folder> - build/package/ClueFinders3.app with the game files inside (for your own use:
#                     it contains the original game, so it must not be published)
#   make test-macos - checks the macOS window, input and sound code
#   make clean
CC ?= gcc
WIN_CC = x86_64-w64-mingw32-gcc
CFLAGS ?= -std=c11 -D_DEFAULT_SOURCE -O2 -g -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers
CORE = src/common.c src/grp.c src/aseq.c src/png.c src/mps.c src/obj.c src/cls_ui.c src/cls_action.c src/cls_scene.c src/cls_anim.c src/cls_char.c src/cls_puzzle.c src/cls_tool.c src/cls_laptrap.c src/mg.c src/cls_mma1.c src/cls_mma2.c src/cls_mma3.c src/cls_ky1.c src/cls_ky2.c src/cls_ky3.c src/cls_ending.c src/dialog.c src/action.c src/world.c src/ttf.c src/snd.c src/smk.c src/main.c
HDRS = $(wildcard src/*.h)

# macOS: Cocoa and AudioToolbox only. MAC_ARCHS="-arch arm64" builds for one processor.
MAC_ARCHS ?= -arch arm64 -arch x86_64
MAC_FLAGS = $(MAC_ARCHS) -mmacosx-version-min=10.13
MAC_LIBS = -framework Cocoa -framework QuartzCore -framework AudioToolbox
APP = build/ClueFinders3.app
# make app GAME=<game folder> takes the icon from your own disc; later builds keep it until make clean
ICON = $(if $(GAME)$(wildcard build/DiscIcon.icns),build/DiscIcon.icns,macos/AppIcon.icns)

ifeq ($(shell uname -s),Darwin)
all: headless app
else
all: headless windows
endif

headless: build/cf3-headless
windows: build/cf3.exe
macos: build/cf3
app: $(APP)/Contents/MacOS/cf3

build/cf3-headless: $(CORE) src/plat_headless.c $(HDRS)
	@mkdir -p build
	$(CC) $(CFLAGS) -o $@ $(CORE) src/plat_headless.c -lm

build/cf3.exe: $(CORE) src/plat_win32.c $(HDRS)
	@mkdir -p build
	$(WIN_CC) $(CFLAGS) -mwindows -static -o $@ $(CORE) src/plat_win32.c -lgdi32 -luser32 -lwinmm

build/cf3: $(CORE) src/plat_macos.m $(HDRS)
	@mkdir -p build
	clang $(CFLAGS) $(MAC_FLAGS) -fobjc-arc -o $@ $(CORE) src/plat_macos.m $(MAC_LIBS)

$(APP)/Contents/MacOS/cf3: build/cf3 macos/Info.plist $(ICON)
	rm -rf $(APP)
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp macos/Info.plist $(APP)/Contents/Info.plist
	cp $(ICON) $(APP)/Contents/Resources/AppIcon.icns
	cp build/cf3 $@
	codesign --force --sign - $(APP)

PKG = build/package/ClueFinders3.app
package: $(APP)/Contents/MacOS/cf3
	sh macos/package.sh "$(GAME)" $(APP) $(PKG)

build/DiscIcon.icns:
	@mkdir -p build
	swift macos/disc_icon.swift "$(GAME)" build/DiscIcon.iconset
	iconutil -c icns -o $@ build/DiscIcon.iconset

build/plat-test: tests/plat_macos_test.m src/plat_macos.m src/common.c $(HDRS)
	@mkdir -p build
	clang $(CFLAGS) -fobjc-arc -Isrc -o $@ tests/plat_macos_test.m src/plat_macos.m src/common.c $(MAC_LIBS)

test-macos: build/plat-test
	./build/plat-test

.PHONY: all headless windows macos app package test-macos clean

clean:
	rm -rf build
