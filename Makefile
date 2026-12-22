# Recipes use set -o pipefail, which /bin/sh does not support everywhere.
SHELL := /bin/bash

# Override with a shell-quoted file list to check only changed Swift files.
SWIFT_FILES ?= .
# Simulators use the newest installed runtime; override when a device name is missing.
IOS_DESTINATION ?= platform=iOS Simulator,name=iPhone 17 Pro,OS=latest
TVOS_DESTINATION ?= platform=tvOS Simulator,name=Apple TV 4K (3rd generation),OS=latest
WATCHOS_DESTINATION ?= platform=watchOS Simulator,name=Apple Watch Series 11 (46mm),OS=latest

.PHONY: setup lint format docs-release test-linux test-macos test-ios test-swift test test-tvos test-watchos test-scripts test-all

setup:

	brew bundle install
	mint bootstrap
	lefthook install

lint: lint-workflows

	mint run --no-install realm/SwiftLint lint --config .swiftlint.yml --quiet --force-exclude $(SWIFT_FILES)

format:

	mint run --no-install nicklockwood/SwiftFormat $(SWIFT_FILES) --config .swiftformat --quiet
	mint run --no-install realm/SwiftLint lint --config .swiftlint.yml --fix --quiet --force-exclude $(SWIFT_FILES)

docs-release:

	bash Scripts/build-documentation.sh "$(VERSION)"

test-linux:
	docker run \
		--rm \
		-v "$(PWD):/workspace" \
		-w /workspace \
		swift:6.3 \
		bash -c 'swift test --scratch-path .build/linux'

test-macos:
	set -o pipefail && \
	xcodebuild test \
		-scheme Mocksmith-Package \
		-destination platform="macOS" | mint run --no-install cpisciotta/xcbeautify -q

test-ios:
	set -o pipefail && \
	xcodebuild test \
		-scheme Mocksmith-Package \
		-destination "$(IOS_DESTINATION)" | mint run --no-install cpisciotta/xcbeautify -q

test-swift:
	set -o pipefail && \
	swift test | mint run --no-install cpisciotta/xcbeautify -q

test: test-swift

test-tvos:
	set -o pipefail && \
	xcodebuild test \
		-scheme Mocksmith-Package \
		-destination "$(TVOS_DESTINATION)" | mint run --no-install cpisciotta/xcbeautify -q

test-watchos:
	set -o pipefail && \
	xcodebuild test \
		-scheme Mocksmith-Package \
		-destination "$(WATCHOS_DESTINATION)" | mint run --no-install cpisciotta/xcbeautify -q

# The generator, build plugin, and prebuilt artifact tests; the last one needs Xcode.
test-scripts:
	MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --product MocksmithGenerator
	generator="$$(MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --show-bin-path)/MocksmithGenerator" && \
	python3 Scripts/test-generator.py "$$generator" && \
	python3 Scripts/compare-generators.py Tools/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator "$$generator"
	python3 Scripts/test-generator.py Tools/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator
	python3 Scripts/test-generator-fingerprint.py
	python3 Scripts/test-plugin-imports.py
	python3 Scripts/test-plugin-tool.py
	python3 Scripts/test-build-plugin.py
	python3 Scripts/test-xcode-build-cache.py

test-all: test-swift test-macos test-ios test-tvos test-watchos test-linux test-scripts

.PHONY: lint-workflows

lint-workflows:
	actionlint
