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

## Publishing the site

Guides and examples live in [Documentation/Site](Documentation/Site). The [central documentation repository](https://github.com/modern-swift-dev/docs) owns the shared Astro theme, builds the guides and DocC API reference, and publishes them daily. For local builds and previews, follow the [docs README](https://github.com/modern-swift-dev/docs/blob/main/README.md).

Keep Markdown guides, example source, and Swift documentation comments in this module. Publish a GitHub release to update the version and release information on the next daily build. Commit documentation sources only.
