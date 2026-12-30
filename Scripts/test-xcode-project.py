#!/usr/bin/env python3
"""Build a sample Xcode project whose targets use the build plugin, and run its tests.

Covers parents in the same target and in other project targets, protocol edits,
additions and removals, and the diagnostic for a parent in a package product.
"""

import hashlib
import plistlib
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

PRODUCT_TYPES = {
    "app": ("com.apple.product-type.application", "wrapper.application"),
    "framework": ("com.apple.product-type.framework", "wrapper.framework"),
    "xctest": ("com.apple.product-type.bundle.unit-test", "wrapper.cfbundle"),
}


def write_project(directory, name, packages, targets):
    """Writes an Xcode project in which each target compiles the folders it names.

    `packages` maps each local package's path to its products. Each target maps
    to its product extension, folders, target dependencies, and package products;
    a target that uses Mocksmith also gets the build plugin. Build settings follow
    Xcode's templates: unit tests of an app run inside it."""
    objects = {}

    def add(key, isa, **values):
        identifier = hashlib.sha256(key.encode()).hexdigest()[:24].upper()
        objects[identifier] = {"isa": isa, **values}
        return identifier

    def configurations(key, settings):
        debug = add(f"{key} debug", "XCBuildConfiguration", name="Debug", buildSettings=settings)
        return add(f"{key} configurations", "XCConfigurationList", buildConfigurations=[debug],
                   defaultConfigurationName="Debug")

    package_of = {}
    for path, products in packages.items():
        reference = add(f"package {path}", "XCLocalSwiftPackageReference", relativePath=str(path))
        package_of |= {product: reference for product in products}

    groups, product_files, native_targets = {}, {}, {}
    for target, (kind, folders, dependencies, products) in targets.items():
        product_type, file_type = PRODUCT_TYPES[kind]
        product_files[target] = add(f"{target} product", "PBXFileReference", explicitFileType=file_type,
                                    path=f"{target}.{kind}", sourceTree="BUILT_PRODUCTS_DIR")
        for folder in folders:
            groups[folder] = add(f"{folder} folder", "PBXFileSystemSynchronizedRootGroup", path=folder,
                                 sourceTree="<group>")
        target_dependencies, product_dependencies, linked, settings = [], [], [], {}
        for other in dependencies:
            if targets[other][0] == "app":
                settings = {"BUNDLE_LOADER": "$(TEST_HOST)",
                            "TEST_HOST": f"$(BUILT_PRODUCTS_DIR)/{other}.app/Contents/MacOS/{other}"}
            target_dependencies.append(add(f"{target} on {other}", "PBXTargetDependency", target=native_targets[other]))
            if targets[other][0] == "framework":
                linked.append(add(f"{target} links {other}", "PBXBuildFile", fileRef=product_files[other]))
        for product in products:
            product_dependencies.append(add(f"{target} uses {product}", "XCSwiftPackageProductDependency",
                                            package=package_of[product], productName=product))
            linked.append(add(f"{target} links {product}", "PBXBuildFile", productRef=product_dependencies[-1]))
        if "Mocksmith" in products:
            plugin = add(f"{target} plugin", "XCSwiftPackageProductDependency", package=package_of["Mocksmith"],
                         productName="plugin:MocksmithBuildPlugin")
            target_dependencies.append(add(f"{target} runs plugin", "PBXTargetDependency", productRef=plugin))
        native_targets[target] = add(
            f"{target} target", "PBXNativeTarget", name=target, productName=target, productType=product_type,
            productReference=product_files[target], buildRules=[], dependencies=target_dependencies,
            packageProductDependencies=product_dependencies,
            fileSystemSynchronizedGroups=[groups[folder] for folder in folders],
            buildPhases=[add(f"{target} sources", "PBXSourcesBuildPhase", files=[]),
                         add(f"{target} frameworks", "PBXFrameworksBuildPhase", files=linked)],
            buildConfigurationList=configurations(target, {
                "PRODUCT_NAME": "$(TARGET_NAME:c99extidentifier)" if kind == "framework" else "$(TARGET_NAME)",
                "PRODUCT_BUNDLE_IDENTIFIER": f"com.example.{target}".replace(" ", "-"),
                **settings,
            }),
        )
    products_group = add("products", "PBXGroup", name="Products", sourceTree="<group>",
                         children=list(product_files.values()))
    project = add(
        "project", "PBXProject", preferredProjectObjectVersion="77", targets=list(native_targets.values()),
        mainGroup=add("main", "PBXGroup", sourceTree="<group>", children=[*groups.values(), products_group]),
        packageReferences=sorted(set(package_of.values())),
        buildConfigurationList=configurations("project", {
            "CODE_SIGN_IDENTITY": "-",
            "ENABLE_TESTABILITY": "YES",
            # The default for new projects.
            "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
            "GENERATE_INFOPLIST_FILE": "YES",
            "MACOSX_DEPLOYMENT_TARGET": "15.0",
            # Run the app, which hosts its tests, without a window or a Dock icon.
            "INFOPLIST_KEY_LSUIElement": "YES",
            "ONLY_ACTIVE_ARCH": "YES",
            "SDKROOT": "macosx",
            "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
            "SWIFT_VERSION": "6.0",
        }),
    )
    path = directory / f"{name}.xcodeproj"
    path.mkdir()
    (path / "project.pbxproj").write_bytes(plistlib.dumps({
        "archiveVersion": "1", "objectVersion": "77", "classes": {}, "objects": objects, "rootObject": project,
    }))
    return path


def main():
    root = Path(__file__).resolve().parent.parent
    scratch = root / ".build"
    scratch.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="xcode-project-test-", dir=scratch) as temporary:
        directory = Path(temporary)

        def write(path, source):
            file = directory / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(source)
            return file

        write("Services/Package.swift", '''// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "Services",
    products: [.library(name: "Services", targets: ["Services"])],
    targets: [.target(name: "Services")]
)
''')
        write("Services/Sources/Services/Service.swift", "public protocol PackageParent { func packaged() -> Int }\n")
        core = write("Core/Core.swift", "public protocol CoreParent { func core() -> Int }\n")
        write("Feature-Kit/Feature.swift", '''import Core
import Mocksmith
protocol Local { func local() -> Int }
@Mockable protocol Feature: Local, CoreParent { func feature() -> Int }
func makeFeature() -> FeatureMock { FeatureMock() }
''')
        # Compiled by both the app and its tests, so each needs its own mock.
        write("Shared/Shared.swift", "import Mocksmith\n@Mockable protocol Shared { func shared() -> Int }\n")
        write("App/App.swift", '''import Mocksmith
import SwiftUI
@Mockable protocol AppService: Shared { func app() -> Int }
@main struct SampleApp: App {
    let service: any AppService = AppServiceMock()
    var body: some Scene { Settings { Text("Sample") } }
}
''')
        write("AppTests/AppTests.swift", '''import Core
@testable import Feature_Kit
import MocksmithTesting
@testable import Sample_App
@Mockable protocol InTests: CoreParent, AppService {}
@Test func usesMocksOfEveryTarget() {
    let tests = InTestsMock()
    Given(tests).core().willReturn(1)
    Given(tests).app().willReturn(2)
    Given(tests).shared().willReturn(3)
    #expect(tests.core() + tests.app() + tests.shared() == 6)
    Verify(tests, 1).core()
    let feature = FeatureMock()
    Given(feature).local().willReturn(4)
    Given(feature).core().willReturn(5)
    #expect(feature.local() + feature.core() == 9)
}
''')
        packages = {root: ["Mocksmith", "MocksmithTesting"], Path("Services"): ["Services"]}
        project = write_project(directory, "Sample", packages, {
            "Core": ("framework", ["Core"], [], []),
            "Feature-Kit": ("framework", ["Feature-Kit"], ["Core"], ["Mocksmith"]),
            "Sample App": ("app", ["App", "Shared"], ["Feature-Kit"], ["Mocksmith"]),
            "AppTests": ("xctest", ["AppTests", "Shared"], ["Core", "Feature-Kit", "Sample App"],
                         ["Mocksmith", "MocksmithTesting", "Services"]),
        })

        def xcodebuild(action):
            return subprocess.run([
                "xcodebuild", "-project", str(project), "-scheme", "AppTests", "-destination", "platform=macOS",
                "-derivedDataPath", str(directory / "DerivedData"), "-skipPackageUpdates", action,
            ], cwd=root, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        def build(label, action="build-for-testing"):
            print(label, flush=True)
            result = xcodebuild(action)
            if result.returncode:
                raise RuntimeError(f"{label} failed:\n{result.stdout[-16000:]}")
            return result.stdout

        def generated_files():
            return {file: file.stat().st_mtime_ns for file in directory.glob("DerivedData/**/*.generated.swift")}

        def generated(target, source):
            files = [file for file in generated_files() if target in file.parts and file.name.startswith(f"{source}.")]
            assert len(files) == 1, (target, source, files)
            return files[0]

        output = build("Initial build and tests", "test")
        assert "Test run with 1 test" in output, output[-16000:]

        timestamps = generated_files()
        build("Unchanged build")
        assert generated_files() == timestamps

        # Every target that inherits the edited protocol, and only those.
        feature, app = generated("Feature_Kit", "Feature"), generated("Sample_App", "App")
        core.write_text(core.read_text().replace("core() -> Int", "core() -> Int; func added() -> Int"))
        build("Edited protocol in another target")
        assert "func added() -> Int" in feature.read_text()
        assert "func added() -> Int" in generated("AppTests", "AppTests").read_text()
        assert app.stat().st_mtime_ns == timestamps[app]

        added = write("Feature-Kit/Added.swift", '''import Mocksmith
@Mockable protocol Added { func value() -> Int }
func makeAdded() -> AddedMock { AddedMock() }
''')
        build("Added protocol")
        assert "class AddedMock:" in generated("Feature_Kit", "Added").read_text()
        added.unlink()
        build("Removed protocol")
        assert not any("AddedMock" in file.read_text() for file in generated_files())

        # Xcode doesn't tell plugins which package products a target uses.
        write("AppTests/Unsupported.swift", '''import Mocksmith
import Services
@Mockable protocol Unsupported: PackageParent {}
''')
        print("Parent in a package product", flush=True)
        result = xcodebuild("build-for-testing")
        diagnostic = [line for line in result.stdout.splitlines()
                      if "Unsupported.swift:" in line and "error: cannot resolve inherited protocol" in line]
        assert result.returncode and diagnostic, result.stdout[-16000:]
        assert "'PackageParent'" in diagnostic[0], diagnostic
        assert "in an Xcode project, so are package products" in diagnostic[0], diagnostic

    print("Xcode project builds, tests, protocol edit/add/remove, and unsupported parent checks passed.")


if __name__ == "__main__":
    main()
