# OpenStat dev tasks.
# AIDEV-NOTE: `swift test` needs XCTest, which ships with full Xcode — NOT with the selected
# Command Line Tools. Xcode is installed but not the active developer dir, so we point at it via
# DEVELOPER_DIR (no sudo xcode-select needed). Build/run work fine with either toolchain.
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

.PHONY: build test run probe clean

build:
	swift build

test:
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift test

run:
	swift run OpenStat

# Headless end-to-end smoke test: drives every real reader on this host and prints live values.
# Exits non-zero if any reader returns nothing. No GUI / menu-bar items created.
probe:
	swift run OSProbe

clean:
	swift package clean
