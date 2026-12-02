# Build and install Snotes. Run `make help` for the targets.

APP_NAME    := Snotes
BUNDLE_ID   := local.snotes.Snotes
CONFIG      ?= Release
BUILD_DIR   ?= build
INSTALL_DIR ?= /Applications

APP       := $(BUILD_DIR)/Build/Products/$(CONFIG)/$(APP_NAME).app
INSTALLED := $(INSTALL_DIR)/$(APP_NAME).app

.DEFAULT_GOAL := build
.PHONY: help project build test run install release icon clean

help:
	@echo "make [build]   build $(APP_NAME).app ($(CONFIG), universal)"
	@echo "make test      run the tests"
	@echo "make run       build and open the app"
	@echo "make install   build and copy to $(INSTALL_DIR)"
	@echo "make release   build signed with Developer ID, notarize, staple, zip"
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

# Signed with the Developer ID certificate and the hardened runtime, then
# notarized and stapled so it opens without warnings. Needs the keychain
# profile made once with:
#   xcrun notarytool store-credentials "$(NOTARY_PROFILE)" --apple-id <id> --team-id $(TEAM_ID)
#
# TEAM_ID, SIGN_IDENTITY and NOTARY_PROFILE live in local.mk (not in git),
# which `make local.mk` writes from the first Developer ID certificate in the
# keychain. Edit it if you have several, or want another profile name.
-include local.mk
NOTARY_PROFILE ?= snotes
RELEASE_DIR    := $(BUILD_DIR)/release
RELEASE_APP    := $(RELEASE_DIR)/Build/Products/Release/$(APP_NAME).app
RELEASE_ZIP    := $(BUILD_DIR)/$(APP_NAME).zip

local.mk:
	@id=$$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1); \
	if [ -z "$$id" ]; then echo "No Developer ID Application certificate in the keychain."; exit 1; fi; \
	team=$$(echo "$$id" | sed 's/.*(\(.*\))$$/\1/'); \
	printf 'SIGN_IDENTITY := %s\nTEAM_ID := %s\nNOTARY_PROFILE := snotes\n' "$$id" "$$team" > local.mk; \
	echo "Wrote local.mk for $$id"

release: local.mk project
	xcodebuild -quiet -project $(APP_NAME).xcodeproj -scheme $(APP_NAME) \
		-configuration Release -destination 'generic/platform=macOS' \
		-derivedDataPath "$(RELEASE_DIR)" \
		CODE_SIGN_IDENTITY="$(SIGN_IDENTITY)" DEVELOPMENT_TEAM=$(TEAM_ID) \
		ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
		OTHER_CODE_SIGN_FLAGS="--timestamp" build
	codesign --verify --strict --verbose=2 "$(RELEASE_APP)"
	rm -f "$(RELEASE_ZIP)"
	ditto -c -k --keepParent "$(RELEASE_APP)" "$(RELEASE_ZIP)"
	xcrun notarytool submit "$(RELEASE_ZIP)" --keychain-profile "$(NOTARY_PROFILE)" --wait | tee "$(BUILD_DIR)/notary.txt"
	@grep -q "status: Accepted" "$(BUILD_DIR)/notary.txt" || { echo "Notarization failed; see: xcrun notarytool log <id> --keychain-profile $(NOTARY_PROFILE)"; exit 1; }
	xcrun stapler staple "$(RELEASE_APP)"
	rm -f "$(RELEASE_ZIP)"
	ditto -c -k --keepParent "$(RELEASE_APP)" "$(RELEASE_ZIP)"
	spctl --assess --type execute --verbose=2 "$(RELEASE_APP)"
	@echo "Ready to distribute: $(RELEASE_ZIP)"

icon:
	swift scripts/make-icon.swift

clean:
	rm -rf "$(BUILD_DIR)" SnotesCore/.build $(APP_NAME).xcodeproj
