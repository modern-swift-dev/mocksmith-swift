#!/usr/bin/env python3
"""Check how the documentation script verifies its archives, with a stub `xcodebuild`."""

import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

SCHEMES = ["Mocksmith", "MocksmithCombine", "MocksmithTesting", "MocksmithXCTest"]
# The ZIP listing must be larger than a pipe's buffer, so that a reader which stops
# at the first match breaks the pipe.
FILES_PER_ARCHIVE = 600
STUB = f"""#!/usr/bin/env python3
import os
from pathlib import Path
import sys

scheme = sys.argv[sys.argv.index("-scheme") + 1]
products = Path(sys.argv[sys.argv.index("-derivedDataPath") + 1]) / "Build/Products"
products.mkdir(parents=True, exist_ok=True)
if scheme != os.environ.get("MISSING_ARCHIVE"):
    data = products / f"Debug/{{scheme}}.doccarchive/data/documentation"
    data.mkdir(parents=True)
    for index in range({FILES_PER_ARCHIVE}):
        (data / f"a-symbol-with-a-long-name-as-in-real-archives-{{index}}.json").touch()
    if scheme != os.environ.get("MISSING_METADATA"):
        (data.parent.parent / "metadata.json").write_text("{{}}")
"""


def main():
    root = Path(__file__).resolve().parent.parent
    with TemporaryDirectory(prefix="mocksmith-documentation-tests-") as directory:
        directory = Path(directory)
        # The script writes to `build` in its repository.
        script = directory / "repository/Scripts/build-documentation.sh"
        script.parent.mkdir(parents=True)
        shutil.copy(root / "Scripts/build-documentation.sh", script)
        stub = directory / "bin/xcodebuild"
        stub.parent.mkdir()
        stub.write_text(STUB)
        stub.chmod(0o755)
        output = directory / "repository/build/Mocksmith-Documentation-1.2.3.zip"

        def build(**environment):
            environment = {**os.environ, "PATH": f"{stub.parent}:{os.environ['PATH']}", **environment}
            return subprocess.run(["bash", str(script), "1.2.3"], env=environment, capture_output=True, text=True)

        result = build()
        assert result.returncode == 0, result.stderr
        assert result.stdout.startswith("Created ") and output.exists(), result.stdout
        with ZipFile(output) as archive:
            names = archive.namelist()
        assert len("\n".join(names)) > 2 * 65536, "the listing fits into a pipe's buffer"
        for scheme in SCHEMES:
            assert f"Mocksmith-Documentation-1.2.3/{scheme}.doccarchive/metadata.json" in names, scheme

        result = build(MISSING_ARCHIVE="MocksmithTesting")
        assert result.returncode == 1, result
        assert "Expected exactly one documentation archive for MocksmithTesting; found 0." in result.stderr, result.stderr
        assert not output.exists(), "a failed build left the previous archive"

        result = build(MISSING_METADATA="MocksmithXCTest")
        assert result.returncode == 1, result
        assert "Documentation archive for MocksmithXCTest is missing metadata.json" in result.stderr, result.stderr

    print("Documentation archive checks passed.")


if __name__ == "__main__":
    main()
