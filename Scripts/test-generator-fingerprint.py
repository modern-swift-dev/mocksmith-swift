#!/usr/bin/env python3
"""Check which Package.swift edits change the prebuilt generator's source fingerprint."""

import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parent.parent
    script = (root / "Scripts/build-generator-artifact.sh").read_text()
    function = re.search(r"^generator_manifest\(\) \{\n.*?^\}\n", script, re.MULTILINE | re.DOTALL)
    assert function, "generator_manifest() not found"
    manifest = (root / "Package.swift").read_text()

    with TemporaryDirectory(prefix="mocksmith-fingerprint-tests-") as directory:
        directory = Path(directory)

        def fingerprint(text):
            (directory / "Package.swift").write_text(text)
            return subprocess.check_output(
                ["bash", "-c", f'{function.group(0)}repo_root="$1"; generator_manifest', "bash", str(directory)],
                text=True,
            )

        def edited(old, new):
            assert manifest.count(old) == 1, old
            return manifest.replace(old, new)

        original = fingerprint(manifest)
        for name in ["MocksmithGeneration", "MocksmithGeneratorCore", "MocksmithGenerator"]:
            assert f'name: "{name}"' in original, (name, original)
        assert "swiftLanguageModes" in original
        assert "MocksmithGeneratorCoreTests" not in original

        # Edits outside the generator's targets leave the committed binary current.
        for old, new in [
            ('.target(name: "MocksmithCombine", dependencies: ["Mocksmith"])',
             '.target(name: "MocksmithCombine", dependencies: ["Mocksmith", "Other"])'),
            ('.testTarget(name: "MocksmithGeneratorCoreTests", dependencies: ["MocksmithGeneratorCore"])',
             '.testTarget(name: "MocksmithGeneratorCoreTests", dependencies: ["MocksmithGeneratorCore", "Other"])'),
            ('.iOS(.v18)', '.iOS(.v26)'),
        ]:
            assert fingerprint(edited(old, new)) == original, old

        # Edits to the generator's targets or language mode require a rebuild.
        for old, new in [
            ('"SwiftSyntaxMacroExpansion", package', '"SwiftSyntaxMacroExpansionRenamed", package'),
            ('.executableTarget(name: "MocksmithGenerator", dependencies: ["MocksmithGeneratorCore"])',
             '.executableTarget(name: "MocksmithGenerator", dependencies: ["MocksmithGeneratorCore", "Other"])'),
            ('.product(name: "SwiftDiagnostics", package: "swift-syntax"),\n', ''),
            ('swiftLanguageModes: [.v6]', 'swiftLanguageModes: [.v5]'),
        ]:
            assert fingerprint(edited(old, new)) != original, old

    # Package.swift accepts a range of swift-syntax versions, but the committed
    # binary is built from the revision Package.resolved pins.
    assert "--force-resolved-versions" in script
    pins = {pin["identity"]: pin["state"]["revision"]
            for pin in json.loads((root / "Package.resolved").read_text())["pins"]}
    provenance = (root / "Tools/MocksmithGenerator.artifactbundle/Provenance.txt").read_text()
    assert f"SwiftSyntax revision: {pins['swift-syntax']}\n" in provenance, provenance

    print("Generator artifact fingerprint checks passed.")


if __name__ == "__main__":
    main()
