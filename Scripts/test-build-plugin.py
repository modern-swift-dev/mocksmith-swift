#!/usr/bin/env python3
"""Build a fixture package with SwiftPM and check the build plugin's generator invocation.

On macOS the plugin uses the bundled generator through a prebuild command, which
runs on every build. Set MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE=1 (or run on Linux)
to exercise the build-command path instead; that also compiles swift-syntax.
"""

import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parent.parent
    build_command = sys.platform != "darwin" or os.environ.get("MOCKSMITH_BUILD_GENERATOR_FROM_SOURCE") == "1"
    scratch = root / ".build"
    scratch.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="plugin-fixture-test-", dir=scratch) as temporary:
        package = Path(temporary) / "Fixture"
        external = Path(temporary) / "External"
        package.mkdir()
        external.mkdir()

        def write_manifest(unimported_name):
            (package / "Package.swift").write_text(f'''// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "PluginFixture",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: {json.dumps(str(root))}), .package(path: "../External")],
    targets: [
        .target(
            name: "App",
            dependencies: [
                "Library",
                {json.dumps(unimported_name)},
                .product(name: "ExtUsed", package: "External"),
                .product(name: "ExtUnused", package: "External"),
                .product(name: "Données", package: "External"),
                .product(name: "extension", package: "External"),
                .product(name: "operator", package: "External"),
                .product(name: "Mocksmith", package: {json.dumps(root.name)}),
            ],
            plugins: [.plugin(name: "MocksmithBuildPlugin", package: {json.dumps(root.name)})]
        ),
        .target(
            name: "CTarget",
            dependencies: ["Library"],
            plugins: [.plugin(name: "MocksmithBuildPlugin", package: {json.dumps(root.name)})]
        ),
        .target(name: "Library", dependencies: ["Deep"]),
        .target(name: "Deep", dependencies: [.product(name: "ExtDeep", package: "External")]),
        .target(name: {json.dumps(unimported_name)}, path: "Sources/Unimported"),
    ]
)
''')

        def write_source(package, target, imports):
            directory = package / "Sources" / target
            directory.mkdir(parents=True, exist_ok=True)
            lines = [f"import {module}" for module in imports]
            (directory / f"{target}.swift").write_text("\n".join([*lines, f"public func {target.lower()}() {{}}", ""]))

        write_manifest("Unimported")
        write_source(package, "App", ["Library", "ExtUsed"])
        write_source(package, "Library", ["Deep"])
        write_source(package, "Deep", ["ExtDeep"])
        write_source(package, "Unimported", [])
        (external / "Package.swift").write_text('''// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "External",
    products: ["ExtUsed", "ExtUnused", "ExtDeep", "Données", "extension", "operator"].map { .library(name: $0, targets: [$0]) },
    targets: [
        .target(name: "ExtUsed", dependencies: ["ExtTransitive", "ExtNotImported"]),
        .target(name: "ExtTransitive"),
        .target(name: "ExtNotImported"),
        .target(name: "ExtUnused"),
        .target(name: "ExtDeep"),
        .target(name: "Données"),
        .target(name: "extension"),
        .target(name: "operator"),
    ]
)
''')
        write_source(external, "ExtUsed", ["ExtTransitive"])
        for target in ("ExtTransitive", "ExtNotImported", "ExtUnused", "ExtDeep"):
            write_source(external, target, [])
        with (external / "Sources/ExtUnused/ExtUnused.swift").open("a") as source:
            source.write("public protocol ExtParent { func ext() -> Int }\n")

        write_source(external, "Données", [])
        with (external / "Sources/Données/Données.swift").open("a") as source:
            source.write("public protocol UnicodeParent { func donnees() -> Int }\n")
        for keyword in ("extension", "operator"):
            write_source(external, keyword, [])
            (external / f"Sources/{keyword}/{keyword}.swift").write_text(
                f"public protocol {keyword.capitalize()}Parent {{ func {keyword}Value() -> Int }}\n")
        # The plugin has nothing to generate for a target without Swift sources.
        (package / "Sources/CTarget/include").mkdir(parents=True)
        (package / "Sources/CTarget/include/CTarget.h").write_text("int c_target(void);\n")
        (package / "Sources/CTarget/CTarget.c").write_text('#include "CTarget.h"\nint c_target(void) { return 1; }\n')

        def build(label):
            print(label, flush=True)
            # The generator's private cache is not a declared output, so deleting
            # it is invisible to the build system; only a generator run restores it.
            for cache in package.glob(".build/plugins/outputs/*/App/*/MocksmithBuildPlugin/generation.cache.json"):
                cache.unlink()
            result = subprocess.run(
                ["swift", "build", "--package-path", str(package)],
                cwd=root, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            if result.returncode:
                raise RuntimeError(f"{label} failed:\n{result.stdout[-16000:]}")
            return generator_arguments().with_name("generation.cache.json").exists()

        def generator_arguments():
            files = list(package.glob(".build/plugins/outputs/*/App/*/MocksmithBuildPlugin/arguments.txt"))
            assert len(files) == 1, files
            return files[0]

        def selected_modules():
            lines = generator_arguments().read_text().split("\n")
            assert lines[lines.index("--target-module") + 1] == "App", lines
            return {lines[index + 1] for index, line in enumerate(lines) if line == "--module"}

        def check_modules(unimported_name):
            """The generator receives every reachable module, imported or not, and
            reads only those that inherited names reach through imports."""
            selected = selected_modules()
            assert {"App", "Library", "Deep", unimported_name, "ExtUsed", "ExtTransitive", "ExtNotImported",
                    "ExtUnused", "ExtDeep", "Données", "Mocksmith"} <= selected, selected
            assert not ({"Unimported", "Renamed", "CTarget"} - {unimported_name}) & selected, selected

        def generated_files():
            return {path: path.stat().st_mtime_ns
                    for path in generator_arguments().parent.glob("GeneratedSources/*.generated.swift")}

        def generated_source():
            return "".join(path.read_text() for path in generated_files())

        assert build("Initial build")
        check_modules("Unimported")
        # SwiftPM's native build system (Linux) relinks the generator on the next
        # build, which reruns it regardless of the plugin's inputs.
        build("Settling build")

        # An unchanged response file keeps its timestamp, so it does not
        # invalidate the generator command it is an input of.
        written = generator_arguments().stat().st_mtime_ns
        # A prebuild command runs on every build.
        assert build("Unchanged build") != build_command
        assert generator_arguments().stat().st_mtime_ns == written

        # Renaming a dependency keeps every input file but changes the module
        # arguments, which reach the generator only through the response file.
        write_manifest("Renamed")
        assert build("Renamed dependency")
        check_modules("Renamed")

        # A new import of a dependency makes its protocols inheritable, without
        # a file list or manifest change that would rerun the plugin on Linux.
        (package / "Sources/App/App.swift").write_text("""import ExtUnused
import ExtUsed
import Library
import Mocksmith
@Mockable protocol Child: ExtParent {}
func useChildMock() -> ChildMock { ChildMock() }
""")
        assert build("Added import")
        assert "class ChildMock:" in generated_source() and "func ext() -> Int" in generated_source(), generated_source()

        # A protocol of the same name in a module that App does not import changes nothing.
        unchanged = generated_files()
        with (external / "Sources/ExtDeep/ExtDeep.swift").open("a") as source:
            source.write("public protocol ExtParent { func wrong() -> Int }\n")
        build("Edited unimported dependency")
        assert generated_files() == unchanged

        parent = external / "Sources/ExtUnused/ExtUnused.swift"
        parent.write_text(parent.read_text().replace("func ext() -> Int", "func ext() -> String"))
        assert build("Edited imported dependency")
        assert "func ext() -> String" in generated_source(), generated_source()

        # However a file spells an import, and whatever literals precede it.
        def write_import_forms(forms):
            for name, (code, parent) in forms.items():
                (package / f"Sources/App/{name}.swift").write_text(
                    f"{code}\nimport Mocksmith\n@Mockable protocol {name}: {parent} {{}}\n"
                    f"func use{name}() -> {name}Mock {{ {name}Mock() }}\n")

        write_import_forms({
            "Unicode": ("import Données", "UnicodeParent"),
            "MultilineAttribute": ("@_spi(\n    Testing\n) import ExtUnused", "ExtParent"),
            "AfterRegex": ("func regex() -> Regex<Substring> { #/ /* /# }\nimport ExtUnused", "ExtParent"),
            "AfterRawString": ('let quote = #"""#\nimport ExtUnused', "ExtParent"),
        })
        build("Import forms")
        assert "func donnees() -> Int" in generated_source(), generated_source()
        write_import_forms({
            "Backticks": ("import `ExtUnused`", "ExtParent"),
            "QualifiedBackticks": ("import `Données`", "`Données`.UnicodeParent"),
        })
        build("Import forms with backticks")
        # Without InternalImportsByDefault, a module imported as internal anywhere in
        # the target needs an access level on each import, also in generated files.
        write_import_forms({
            "Keyword": ("import `operator`", "OperatorParent"),
            "Internal": ("internal import `extension`", "ExtensionParent"),
            "InternalScoped": ("internal import protocol `extension`.ExtensionParent", "ExtensionParent"),
            "InternalPreconcurrency": ("@preconcurrency internal import `extension`", "ExtensionParent"),
            "InternalTestable": ("@testable internal import `extension`", "ExtensionParent"),
            "InternalConditional": ("#if canImport(`extension`)\ninternal import `extension`\n#endif", "ExtensionParent"),
        })
        build("Import forms with keywords and access levels")
        assert "func operatorValue() -> Int" in generated_source() and "func extensionValue() -> Int" in generated_source()

    mode = "build command" if build_command else "prebuild command"
    print(f"Build plugin module, import form, and response-file checks passed ({mode}).")


if __name__ == "__main__":
    main()
