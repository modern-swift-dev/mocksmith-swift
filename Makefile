# Recipes use set -o pipefail, which /bin/sh does not support everywhere.
SHELL := /bin/bash

# Override with a shell-quoted file list to check only changed Swift files.
SWIFT_FILES ?= .
# Simulators that Xcode 27.3 creates by default; override to use others.
IOS_DESTINATION ?= platform=iOS Simulator,name=iPhone 18 Pro,OS=27.3
TVOS_DESTINATION ?= platform=tvOS Simulator,name=Apple TV 4K (4th generation),OS=27.3
WATCHOS_DESTINATION ?= platform=watchOS Simulator,name=Apple Watch Series 12 (46mm),OS=27.3

.PHONY: setup lint format docs-release test-documentation-samples test-linux test-macos test-ios test-swift test test-tvos test-watchos test-scripts test-all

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

test-documentation-samples:
	python3 Scripts/test-documentation-samples.py

test-linux:
	docker run \
		--rm \
		-v "$(PWD):/workspace" \
		-w /workspace \
		swift:6.4 \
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

# The generator, installation, build plugin, documentation, and prebuilt artifact tests; the last two need Xcode.
test-scripts:
	MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --product MocksmithGenerator
	MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --target Mocksmith
	products="$$(MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --show-bin-path)" && \
	bundled=Tools/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator && \
	CI=1 python3 Scripts/test-generator.py "$$products/MocksmithGenerator" && \
	python3 Scripts/compare-generators.py "$$bundled" "$$products/MocksmithGenerator" && \
	CI=1 python3 Scripts/test-generator.py "$$bundled" --products "$$products"
	python3 Scripts/test-generator-fingerprint.py
	python3 Scripts/test-installation.py
	python3 Scripts/test-plugin-tool.py
	python3 Scripts/test-build-plugin.py
	python3 Scripts/test-documentation.py
	python3 Scripts/test-documentation-samples.py
	python3 Scripts/test-xcode-build-cache.py
	python3 Scripts/test-xcode-project.py

test-all: test-swift test-macos test-ios test-tvos test-watchos test-linux test-scripts

.PHONY: lint-workflows

lint-workflows:
	actionlint
