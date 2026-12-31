#!/usr/bin/env python3
"""Follow the documented installation in a package that depends on Mocksmith by URL.

The manifest and the test files come from the documentation's own snippets, so
an instruction that does not work as written fails here.
"""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

REPOSITORY = "https://github.com/modern-swift-dev/mocksmith-swift.git"
SWIFT_SYNTAX = "https://github.com/swiftlang/swift-syntax.git"


def run(*command, cwd):
    result = subprocess.run(command, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode:
        raise RuntimeError(f"{' '.join(map(str, command))} failed:\n{result.stdout[-16000:]}")
    return result.stdout


def commit(repository, tag):
    """Commits everything in `repository` and tags it, without the user's git settings."""
    git = ["git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false",
           "-c", "tag.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
    run(*git, "init", "--quiet", cwd=repository)
    run(*git, "add", "--all", "--force", cwd=repository)
    run(*git, "commit", "--quiet", "--message", "Snapshot", cwd=repository)
    run(*git, "tag", tag, cwd=repository)


def snippet(document, containing):
    """The only Swift code block of `document` with the given text."""
    blocks = [block for block in re.findall(r"^```swift(?: title=\"[^\"]+\")?\n(.*?)^```", document.read_text(), re.MULTILINE | re.DOTALL)
              if containing in block]
    assert len(blocks) == 1, (document, containing, blocks)
    return blocks[0]


def main():
    root = Path(__file__).resolve().parent.parent
    readme = root / "README.md"
    scratch = root / ".build"
    scratch.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="installation-test-", dir=scratch) as temporary:
        temporary = Path(temporary)

        # A repository with the working tree's contents, newer than any release.
        mocksmith = temporary / "mocksmith-swift"
        # In a CI container the checkout can belong to another user, which git refuses by default.
        files = run("git", "-c", f"safe.directory={root}", "ls-files", "--cached", "--others", "--exclude-standard", cwd=root).splitlines()
        for file in files:
            source = root / file
            if source.exists() or source.is_symlink():
                copy = mocksmith / file
                copy.parent.mkdir(parents=True, exist_ok=True)
                if source.is_symlink():
                    copy.symlink_to(os.readlink(source))
                else:
                    copy.write_bytes(source.read_bytes())
                    copy.chmod(source.stat().st_mode)
        commit(mocksmith, "1.999.0")

        def write_package(name, dependencies, targets):
            package = temporary / name
            package.mkdir()
            (package / "Package.swift").write_text(f'''// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "App",
    platforms: [.macOS(.v15)],
    {dependencies},
    targets: [{targets}]
)
''')
            return package

        dependencies = snippet(readme, "dependencies: [\n    .package(")
        assert REPOSITORY in dependencies, dependencies
        dependencies = dependencies.replace(REPOSITORY, mocksmith.as_uri()).strip()

        def check_examples():
            print("Documented installation and first examples", flush=True)
            examples = {
                "ReadmeTests": (readme, readme),
                "SiteTests": (root / "Documentation/Site/documentation/getting-started/index.md", root / "Documentation/Site/index.md"),
            }
            targets = [snippet(installation, ".testTarget(").replace('"AppTests"', json.dumps(name))
                       for name, (installation, _) in examples.items()]
            package = write_package("App", dependencies, ",\n".join(targets))
            for name, (_, example) in examples.items():
                tests = package / "Tests" / name
                tests.mkdir(parents=True)
                (tests / "WeatherServiceTests.swift").write_text(snippet(example, "@Test func readsTheTemperature()"))
            output = run("swift", "test", cwd=package)
            # SwiftPM runs each test target separately.
            assert len(re.findall(r"Test run with 1 test .*passed", output)) == len(examples), output[-16000:]

        def check_later_swift_syntax():
            # Only the manifest matters for resolution, so a stub stands in for a
            # later swift-syntax 604 release than any that exists.
            print("Later swift-syntax 604 release", flush=True)
            swift_syntax = temporary / "swift-syntax"
            swift_syntax.mkdir()
            products = sorted(set(re.findall(r'name: "(\w+)", package: "swift-syntax"', (root / "Package.swift").read_text())))
            (swift_syntax / "Package.swift").write_text(f'''// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "swift-syntax",
    products: {json.dumps(products)}.map {{ .library(name: $0, targets: [$0]) }},
    targets: {json.dumps(products)}.map {{ .target(name: $0) }}
)
''')
            for product in products:
                source = swift_syntax / "Sources" / product / "Empty.swift"
                source.parent.mkdir(parents=True)
                source.write_text("")
            commit(swift_syntax, "604.999.0")
            package = write_package(
                "Later", dependencies.removesuffix("]") + f', .package(url: "{SWIFT_SYNTAX}", exact: "604.999.0")]', "")
            run("swift", "package", "config", "set-mirror", "--original", SWIFT_SYNTAX,
                "--mirror", swift_syntax.as_uri(), cwd=package)
            run("swift", "package", "resolve", cwd=package)
            pins = {pin["identity"]: pin["state"].get("version")
                    for pin in json.loads((package / "Package.resolved").read_text())["pins"]}
            assert pins["swift-syntax"] == "604.999.0" and pins["mocksmith-swift"] == "1.999.0", pins

        # Only the first check builds anything, so they can run together.
        with ThreadPoolExecutor() as executor:
            for check in [executor.submit(check_examples), executor.submit(check_later_swift_syntax)]:
                check.result()

    print("Installation checks passed.")


if __name__ == "__main__":
    main()
