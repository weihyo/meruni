"""Cross-compile every release target once into an isolated install prefix."""

import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "zig-out/release-build"
TARGETS = (
    "x86_64-linux-gnu",
    "aarch64-linux-gnu",
    "aarch64-macos",
    "x86_64-macos",
    "x86_64-windows-gnu",
)


def build(directory):
    directory.mkdir(parents=True)
    for target in TARGETS:
        print(f"Building {target}", flush=True)
        subprocess.run(
            [
                "zig",
                "build",
                f"-Dtarget={target}",
                "-Dbindings=true",
                "--release=safe",
                "--prefix",
                directory / target,
            ],
            cwd=ROOT,
            check=True,
        )


def build_release():
    # Never package a stale file from an earlier or interrupted cross-build.
    BUILD.parent.mkdir(parents=True, exist_ok=True)
    if BUILD.exists():
        shutil.rmtree(BUILD)
    with tempfile.TemporaryDirectory(dir=BUILD.parent) as tmp:
        prefixes = Path(tmp) / "prefixes"
        build(prefixes)
        prefixes.rename(BUILD)


if __name__ == "__main__":
    build_release()
