# Only needs the Xcode Command Line Tools (swiftc). No third-party dependencies.
LIB    := Sources/Policy.swift Sources/Guard.swift
LABEL  := local.btmicguard
APPDIR := $(HOME)/Library/Application Support/btmicguard
AGENT  := $(HOME)/Library/LaunchAgents/$(LABEL).plist
LOG    := $(HOME)/Library/Logs/btmicguard.log
APP    := build/BT Mic Guard.app
DMG    := build/BT-Mic-Guard-$(shell plutil -extract CFBundleShortVersionString raw App/Info.plist).dmg

.PHONY: all test app dmg install uninstall clean
all: build/btmicguard

build/btmicguard: $(LIB) Sources/main.swift
	@mkdir -p build
	swiftc -O $^ -o $@

build/tests: $(LIB) App/App.swift Tests/main.swift
	@mkdir -p build
	swiftc -warnings-as-errors $^ -o $@

# Never changes the audio setup: BTMICGUARD_DRY_RUN disables the only function that writes to it.
test: build/btmicguard build/tests
	BTMICGUARD_DRY_RUN=1 BTMICGUARD_STATE_DIR="$$(mktemp -d)" ./build/tests

# The menu-bar app, for the kind of Mac that builds it (Apple silicon or Intel) and macOS 13 or later.
# ponytail: ad-hoc signature, so macOS blocks a downloaded copy until its user allows it. With an Apple
# Developer account: sign with its identity and --options runtime, then notarize the .dmg.
app: build/app build/AppIcon.icns App/Info.plist
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp build/app "$(APP)/Contents/MacOS/btmicguard"
	cp build/AppIcon.icns "$(APP)/Contents/Resources/"
	cp App/Info.plist "$(APP)/Contents/"
	codesign --force --sign - "$(APP)"

build/app: $(LIB) App/App.swift App/main.swift
	@mkdir -p build
	swiftc -O -target $(shell uname -m)-apple-macos13.0 $^ -o $@

build/AppIcon.icns: App/icon.swift
	swift $< build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o $@

dmg: app
	rm -rf build/dmg && mkdir build/dmg
	cp -R "$(APP)" build/dmg/
	cp App/Leeme.txt "build/dmg/Léeme.txt"
	ln -s /Applications build/dmg/Aplicaciones
	hdiutil create -quiet -ov -volname "BT Mic Guard" -srcfolder build/dmg -format UDZO "$(DMG)"
	hdiutil verify -quiet "$(DMG)"
	@echo "$(DMG)"

build/$(LABEL).plist: launchd.plist
	@mkdir -p build
	sed -e 's|@BIN@|$(APPDIR)/btmicguard|' -e 's|@LOG@|$(LOG)|' $< > $@
	plutil -lint $@

# Opt-in: starts the guard now and at every login. `make uninstall` removes everything it adds.
# The binary is copied out of the repo so that moving or deleting the repo does not break it.
install: build/btmicguard build/$(LABEL).plist
	mkdir -p "$(APPDIR)" "$(HOME)/Library/LaunchAgents"
	launchctl bootout "gui/$$(id -u)/$(LABEL)" 2>/dev/null && sleep 1 || true
	install -m 755 build/btmicguard "$(APPDIR)/btmicguard" # replaces the file: macOS kills a signed binary overwritten in place
	cp build/$(LABEL).plist "$(AGENT)"
	launchctl bootstrap "gui/$$(id -u)" "$(AGENT)"

uninstall:
	launchctl bootout "gui/$$(id -u)/$(LABEL)" 2>/dev/null || true
	rm -f "$(AGENT)" "$(LOG)"
	rm -rf "$(APPDIR)"

clean:
	rm -rf build
