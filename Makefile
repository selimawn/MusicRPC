APP_NAME    := MusicRPC
BUNDLE_ID   := me.selimawn.musicrpc
BUILD_DIR   := build
APP         := $(BUILD_DIR)/$(APP_NAME).app

.PHONY: all build bundle app icon install run clean

all: app

build:
	swift build -c release

bundle: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp ".build/release/$(APP_NAME)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp "Resources/Info.plist" "$(APP)/Contents/Info.plist"
	if [ -f "Resources/AppIcon.icns" ]; then cp "Resources/AppIcon.icns" "$(APP)/Contents/Resources/AppIcon.icns"; fi
	if [ -d "Resources/en.lproj" ]; then cp -R "Resources/en.lproj" "$(APP)/Contents/Resources/"; fi
	if [ -d "Resources/fr.lproj" ]; then cp -R "Resources/fr.lproj" "$(APP)/Contents/Resources/"; fi
	codesign --force --sign - --identifier "$(BUNDLE_ID)" "$(APP)"
	@echo "Built $(APP)"

app: bundle

icon:
	swift scripts/make_icon.swift
	bash scripts/make_icns.sh

install: app
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(APP)" "/Applications/"
	@echo "Installed /Applications/$(APP_NAME).app"

run: app
	open "$(APP)"

clean:
	swift package clean
	rm -rf "$(BUILD_DIR)"