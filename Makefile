# Build and install Snotes. Run `make help` for the targets.

APP_NAME    := Snotes
BUNDLE_ID   := local.snotes.Snotes
CONFIG      ?= Release
BUILD_DIR   ?= build
INSTALL_DIR ?= /Applications

APP       := $(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME).app
INSTALLED := $(INSTALL_DIR)/$(APP_NAME).app

.DEFAULT_GOAL := build
.PHONY: help project build test run install icon clean

help:
	@echo "make [build]   build $(APP_NAME).app ($(CONFIG), universal)"
	@echo "make test      run the tests"
	@echo "make run       build and open the app"
	@echo "make install   build and copy to $(INSTALL_DIR)"
	@echo "make icon      redraw the app icon"
	@echo "make project   generate $(APP_NAME).xcodeproj"
	@echo "make clean     remove build output"

project:
	@command -v xcodegen >/dev/null || { echo "xcodegen is required: brew install xcodegen"; exit 1; }
	xcodegen generate --quiet

build: project
	xcodebuild -quiet -project $(APP_NAME).xcodeproj -scheme $(APP_NAME) \
		-configuration $(CONFIG) -destination 'generic/platform=macOS' \
		-derivedDataPath "$(BUILD_DIR)" build
	@echo "Built $(APP)"

test:
	swift test --package-path SnotesCore

run: build
	open "$(APP)"

# Replacing a running app is unsafe, and so is replacing a different app that
# happens to have the same name.
install: build
	@if pgrep -x $(APP_NAME) >/dev/null; then \
		echo "$(APP_NAME) is running. Quit it, then run make install again."; exit 1; \
	fi
	@if [ -e "$(INSTALLED)" ]; then \
		found=$$(defaults read "$(abspath $(INSTALLED))/Contents/Info" CFBundleIdentifier 2>/dev/null); \
		if [ "$$found" != "$(BUNDLE_ID)" ]; then \
			echo "$(INSTALLED) is not this app; not replacing it."; exit 1; \
		fi; \
	fi
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALLED)"
	ditto "$(APP)" "$(INSTALLED)"
	@echo "Installed $(INSTALLED)"

icon:
	swift scripts/make-icon.swift

clean:
	rm -rf "$(BUILD_DIR)" SnotesCore/.build $(APP_NAME).xcodeproj
