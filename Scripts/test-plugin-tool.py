#!/usr/bin/env python3
"""Check how the build plugin classifies its generator executable, using standalone Swift.

The plugin must choose a prebuild command only for the bundled binary: SwiftPM
rejects a prebuild command that runs an executable built from source.
"""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parent.parent
    plugin = root / "Plugins/MocksmithBuildPlugin"
    # Package.swift reads the opt-in when SwiftPM or Xcode evaluates the manifest,
    # possibly with another environment; a second read here could disagree.
    assert "MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE" not in (plugin / "plugin.swift").read_text()

    cases = {
        str(root / "Tools/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator"): "prebuilt",
        "/App/.build/artifacts/mocksmith-swift/MocksmithGeneratorPrebuilt/MocksmithGenerator.artifactbundle/bin/MocksmithGenerator": "prebuilt",
        "/App/.build/debug/MocksmithGenerator": "builtFromSource",
        "/App/.build/arm64-apple-macosx/debug/MocksmithGenerator-tool": "builtFromSource",
        "/DerivedData/Build/Products/Debug/MocksmithGenerator": "builtFromSource",
    }
    with TemporaryDirectory(prefix="mocksmith-plugin-tool-tests-") as directory:
        directory = Path(directory)
        harness = directory / "main.swift"
        executable = directory / "classify"
        harness.write_text('''import Foundation
for path in CommandLine.arguments.dropFirst() {
    print(GeneratorTool(executable: URL(fileURLWithPath: path)))
}
''')
        subprocess.run([
            "swiftc", "-swift-version", "6", str(harness), str(plugin / "GeneratorTool.swift"), "-o", str(executable),
        ], cwd=root, check=True)
        output = subprocess.check_output([str(executable), *cases], cwd=root, text=True).split()
        assert output == list(cases.values()), output

    print("Build plugin generator classification checks passed.")


if __name__ == "__main__":
    main()
