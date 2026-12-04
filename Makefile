# OpenStat dev tasks.
# AIDEV-NOTE: every target needs full Xcode, NOT the selected Command Line Tools: `swift test` needs
# XCTest, and the SwiftUI views need Xcode's SwiftUIMacros plugin (`@State` is a macro in the
# macOS 26 SDK; CLT lacks the plugin). Xcode is installed but not the active developer dir, so we
# export DEVELOPER_DIR (no sudo xcode-select needed).
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

.PHONY: build test run probe clean icon installer-art

build:
	swift build

test:
	swift test

run:
	swift run OpenStat

# Headless end-to-end smoke test: drives every real reader on this host and prints live values.
# Exits non-zero if any reader returns nothing. No GUI / menu-bar items created.
probe:
	swift run OSProbe

clean:
	swift package clean

# Redraw Resources/AppIcon.icns from scripts/make-icon.swift (the icon is code; commit the result).
icon:
	swift scripts/make-icon.swift build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns

# Redraw the installer (DMG) window background from scripts/make-installer-art.swift; commit the result.
installer-art:
	swift scripts/make-installer-art.swift build/art
	tiffutil -cathidpicheck build/art/dmg-background.png build/art/dmg-background@2x.png -out Resources/dmg/background.tiff
