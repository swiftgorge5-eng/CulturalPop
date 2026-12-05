#!/usr/bin/env python3
"""Build a FunctionGraph Python 3.12 x86_64 Linux deployment ZIP."""

import argparse
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--output", type=Path, default=root / "release" / "CulturalPop_FunctionGraph.zip")
args = parser.parse_args()
args.output.parent.mkdir(parents=True, exist_ok=True)
with TemporaryDirectory(prefix="culturalpop-function-") as name:
    dependencies = Path(name)
    subprocess.run(
        [sys.executable, "-m", "pip", "install", "--disable-pip-version-check",
         "--target", name, "--platform", "manylinux_2_28_x86_64", "--implementation", "cp",
         "--python-version", "3.12", "--abi", "cp312", "--only-binary=:all:", "--no-compile",
         "-r", str(root / "cloud" / "requirements.txt")],
        check=True,
    )
    with ZipFile(args.output, "w", ZIP_DEFLATED) as archive:
        archive.write(root / "cloud" / "index.py", "index.py")
        archive.write(root / "cloud" / "catalog_store.py", "catalog_store.py")
        archive.write(root / "knowledge" / "catalog.json", "catalog.json")
        for path in sorted(dependencies.rglob("*")):
            if path.is_file() and "__pycache__" not in path.parts:
                archive.write(path, path.relative_to(dependencies).as_posix())
with ZipFile(args.output) as archive:
    assert archive.testzip() is None
    assert {"index.py", "catalog.json", "PIL/__init__.py"}.issubset(archive.namelist())
print(f"{args.output.name}: {args.output.stat().st_size} bytes")
