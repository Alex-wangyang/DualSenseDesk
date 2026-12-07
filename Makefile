BUILD := build
APP := $(BUILD)/DualSenseDesk.app
BIN := $(APP)/Contents/MacOS/DualSenseDesk
ARCH := $(shell uname -m)
FLAGS := -swift-version 5
ASSETS := LICENSE Resources/DualSense.scn Resources/Model-Credits.txt Resources/PS5MacCompanion-LICENSE.txt
STRINGS := $(foreach lang,en zh-Hans,$(addprefix Resources/$(lang).lproj/,Localizable.strings InfoPlist.strings))
SOURCES := $(wildcard Sources/*.swift)
ICON := $(BUILD)/AppIcon.icns
VERSION := $(shell plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
DMG := build/DualSenseDesk-$(VERSION)-universal.dmg

.DELETE_ON_ERROR:
.PHONY: all test package
all: $(BIN)

$(BUILD)/DualSenseDesk-%: $(SOURCES) Makefile
	mkdir -p "$(BUILD)"
	xcrun swiftc $(FLAGS) -target $*-apple-macos13.0 -parse-as-library -O $(SOURCES) -o "$@"

$(ICON): Artwork/AppIcon.png Makefile
	mkdir -p "$(BUILD)/AppIcon.iconset"
	@set -e; for size in 16 32 128 256 512; do \
	  sips -z $$size $$size "$<" --out "$(BUILD)/AppIcon.iconset/icon_$${size}x$${size}.png" >/dev/null; \
	  double=$$((size * 2)); \
	  sips -z $$double $$double "$<" --out "$(BUILD)/AppIcon.iconset/icon_$${size}x$${size}@2x.png" >/dev/null; \
	done
	iconutil -c icns "$(BUILD)/AppIcon.iconset" -o "$@"

$(BIN): $(BUILD)/DualSenseDesk-arm64 $(BUILD)/DualSenseDesk-x86_64 $(ICON) Resources/Info.plist $(ASSETS) $(STRINGS)
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	lipo -create $(filter %/DualSenseDesk-arm64 %/DualSenseDesk-x86_64,$^) -output "$@"
	cp Resources/Info.plist "$(APP)/Contents/"
	cp $(ASSETS) "$(ICON)" "$(APP)/Contents/Resources/"
	@set -e; for path in $(STRINGS); do \
	  mkdir -p "$(APP)/Contents/$${path%/*}"; cp "$$path" "$(APP)/Contents/$$path"; \
	done
	codesign --force --sign - "$(APP)"

test: all
	xcrun swiftc $(FLAGS) -target $(ARCH)-apple-macos13.0 Sources/Records.swift Sources/Store.swift Sources/USBPairing.swift Sources/DeviceLibrary.swift Sources/LivePad.swift Sources/Preferences.swift Sources/USBPairingSetting.swift Sources/CloudSync.swift Tests/main.swift -o "$(BUILD)/record-tests"
	"$(BUILD)/record-tests"
	plutil -lint "$(APP)/Contents/Info.plist" $(STRINGS)
	lipo -verify_arch arm64 "$(BIN)"
	lipo -verify_arch x86_64 "$(BIN)"
	codesign --verify --deep --strict --all-architectures "$(APP)"

package: test $(DMG)
	hdiutil verify "$(DMG)"
	cd build && shasum -a 256 "$(notdir $(DMG))" > "$(notdir $(DMG)).sha256"

$(DMG): $(BIN) Makefile
	@set -eu; stage=$$(mktemp -d build/package.XXXXXX); trap 'rm -rf "$$stage"' EXIT; \
	  bundle="$$stage/image/DualSenseDesk.app"; \
	  $(MAKE) APP="$$bundle" all; \
	  codesign --verify --deep --strict --all-architectures "$$bundle"; \
	  ln -s /Applications "$$stage/image/Applications"; \
	  hdiutil create -volname "DualSense Desk" -fs HFS+ -srcfolder "$$stage/image" -format UDZO "$$stage/app.dmg"; \
	  mv "$$stage/app.dmg" "$@"
