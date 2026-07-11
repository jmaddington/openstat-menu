# OpenStat dev tasks.
# AIDEV-NOTE: `swift test` needs XCTest, which ships with full Xcode — NOT with the selected
# Command Line Tools. Xcode is installed but not the active developer dir, so we point at it via
# DEVELOPER_DIR (no sudo xcode-select needed). Build/run work fine with either toolchain.
DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

.PHONY: build test run clean

build:
	swift build

test:
	DEVELOPER_DIR=$(DEVELOPER_DIR) swift test

run:
	swift run OpenStat

clean:
	swift package clean
