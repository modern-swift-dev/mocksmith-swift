# Contributing to Mocksmith

## Updating the generator

The macOS build plugin uses the universal executable in `Tools/MocksmithGenerator.artifactbundle`. After changing `Sources/MocksmithGenerator`, `Sources/MocksmithGeneratorCore`, `Sources/MocksmithGeneration`, or their pinned dependencies, rebuild and verify it with the selected Xcode toolchain:

```bash
Scripts/build-generator-artifact.sh
Scripts/build-generator-artifact.sh --check
python3 Scripts/test-generator.py Tools/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator
python3 Scripts/test-xcode-build-cache.py
```

Rebuild the artifact once before you push, not for each commit: one rebuild covers all the commits being pushed, and each rebuild adds about 6 MB to the history. The bundle records source hashes, dependency revisions, compiler information, and licenses. CI only runs on Linux, so before merging, compare the bundled generator's output for this package's plugin targets with a generator built from source:

```bash
MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --product MocksmithGenerator
python3 Scripts/compare-generators.py Tools/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator "$(MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --show-bin-path)/MocksmithGenerator"
```

The packaging script bootstraps from source even when the bundle does not exist.

`make test-scripts` runs the Python scripts above, along with the other generator, installation, build plugin, and documentation tests; it does not rebuild or check the artifact. The pre-commit hook installed by `make setup` runs `Scripts/build-generator-artifact.sh --check` when a commit changes the artifact's fingerprinted inputs. Until the rebuild, skip only that hook with `LEFTHOOK_EXCLUDE=generator-artifact git commit`.

For generator development without rebuilding the artifact, use `MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 swift build --product MocksmithGenerator` and pass that executable to `Scripts/test-generator.py`. This opt-in also uses the original build-command plugin path; do not set it for normal Xcode builds when checking cache performance. Linux builds continue to build the tool from source automatically.

## Documentation

The guides are Markdown files in [Documentation/Site](Documentation/Site). The [central documentation repository](https://github.com/modern-swift-dev/docs) builds them and the API reference into the website. Its README explains how guides are organized and how to preview them. A change appears on the website after the next release of this package.

The README of this repository only introduces the package. Put everything else in a guide.

Run `make test-documentation-samples` after changing a page. It compiles and runs every Swift sample of the README and the guides. The statements of a page form one test, so a sample can use what the page showed before it. Put `<!-- separate example -->` above a sample that starts over, and `<!-- not compiled: reason -->` above one that is not code to run. Run it on macOS after changing the Combine or Objective-C guide, because CI runs on Linux.

`make docs-release VERSION=1.0.1` builds `build/Mocksmith-Documentation-1.0.1.zip` with the API reference of each library. Unzip it, and open a `.doccarchive` in Xcode.
