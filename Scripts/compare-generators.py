#!/usr/bin/env python3
"""Run two MocksmithGenerator executables over this package's plugin targets and compare their output.

`make test-scripts` compares the bundled binary with one built from source. Equal output shows
that the binary matches its source, independent of the toolchain that built it.
"""

import argparse
import difflib
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

# Source modules available to the plugin targets, as the build plugin passes them.
MODULES = {
    "Mocksmith": "Sources/Mocksmith",
    "MocksmithTesting": "Sources/MocksmithTesting",
    "MocksmithXCTest": "Sources/MocksmithXCTest",
    "MocksmithInheritanceFixture": "Sources/MocksmithInheritanceFixture",
    "MocksmithDefaultIsolationTests": "Tests/MocksmithDefaultIsolationTests",
    "MocksmithIntegrationTests": "Tests/MocksmithIntegrationTests",
    "MocksmithInternalImportsTests": "Tests/MocksmithInternalImportsTests",
    "MocksmithNameClashTests": "Tests/MocksmithNameClashTests",
    "MocksmithObjectiveCTests": "Tests/MocksmithObjectiveCTests",
    "MocksmithSamples": "samples/Tests",
}
EXTERNAL_MODULES = "Tests/Fixtures/external-protocols/Sources"
TARGETS = ["MocksmithInheritanceFixture", "MocksmithDefaultIsolationTests", "MocksmithIntegrationTests",
           "MocksmithInternalImportsTests", "MocksmithNameClashTests", "MocksmithObjectiveCTests", "MocksmithSamples"]


def generate(generator, root, directory):
    """Returns each target's generated files by name, and the generator's diagnostics."""
    modules = MODULES | {path.name: path for path in sorted((root / EXTERNAL_MODULES).iterdir()) if path.is_dir()}

    def sources(module):
        return sorted(str(path) for path in (root / modules[module]).rglob("*.swift"))

    results = {}
    for target in TARGETS:
        output = directory / target
        arguments = ["--output-directory", str(output), "--cache", str(directory / f"{target}.cache.json"),
                     "--target-module", target]
        for index, source in enumerate(sources(target)):
            arguments += ["--output", source, f"{index}.generated.swift"]
        for module in modules:
            arguments += ["--module", module, *sources(module)]
        response = directory / f"{target}.arguments.txt"
        response.write_text("\n".join(arguments))
        result = subprocess.run([str(generator), f"@{response}"], cwd=root, text=True, capture_output=True)
        if result.returncode:
            sys.exit(f"{generator} failed for {target}:\n{result.stderr}")
        files = {path.name: path.read_text() for path in sorted(output.glob("*.generated.swift"))}
        results[target] = (files, result.stderr)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("first", type=Path)
    parser.add_argument("second", type=Path)
    arguments = parser.parse_args()
    root = Path(__file__).resolve().parent.parent

    with TemporaryDirectory(prefix="mocksmith-generator-comparison-") as directory:
        directory = Path(directory)
        (directory / "first").mkdir()
        (directory / "second").mkdir()
        first = generate(arguments.first.resolve(), root, directory / "first")
        second = generate(arguments.second.resolve(), root, directory / "second")

    differences = []
    for target in TARGETS:
        (first_files, first_diagnostics), (second_files, second_diagnostics) = first[target], second[target]
        assert any("Mock" in text for text in first_files.values()), f"{target} generated no mocks"
        for name in sorted(first_files.keys() | second_files.keys()):
            differences += difflib.unified_diff(
                first_files.get(name, "").splitlines(keepends=True), second_files.get(name, "").splitlines(keepends=True),
                f"{arguments.first} {target}/{name}", f"{arguments.second} {target}/{name}",
            )
        differences += difflib.unified_diff(
            first_diagnostics.splitlines(keepends=True), second_diagnostics.splitlines(keepends=True),
            f"{arguments.first} {target} diagnostics", f"{arguments.second} {target} diagnostics",
        )
    if differences:
        sys.stdout.writelines(differences)
        sys.exit("The generators produced different output.")
    print(f"Both generators produced identical output for {', '.join(TARGETS)}.")


if __name__ == "__main__":
    main()
