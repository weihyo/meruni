"""Build the same release directory for a local rehearsal and a GitHub tag push."""

import argparse
import hashlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGETS = (
    "x86_64-linux-gnu",
    "aarch64-linux-gnu",
    "aarch64-macos",
    "x86_64-macos",
    "x86_64-windows-gnu",
)
NOTICES = (
    "LICENSE",
    "THIRD_PARTY_NOTICES.md",
    "LICENSES/lovely-mermaid-0.3.3.txt",
    "src/unicode/LICENSE.txt",
)
DOCS = (
    "README.md",
    "CHANGELOG.md",
    "docs/core-design.md",
    "docs/syntax-parity.md",
    "docs/acceptance.md",
)


def release_info(tag):
    manifest = (ROOT / "build.zig.zon").read_text(encoding="utf-8")
    match = re.search(r'^\s*\.version\s*=\s*"(\d+\.\d+\.\d+)",', manifest, re.MULTILINE)
    if not match:
        raise SystemExit("Expected a stable version in build.zig.zon")
    version = match[1]
    if tag is not None and tag != f"v{version}":
        raise SystemExit(f"Expected tag v{version}, got {tag!r}")

    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    notes = []
    for section in re.split(r"^## +", changelog, flags=re.MULTILINE)[1:]:
        heading, _, body = section.partition("\n")
        if heading.split(" - ", 1)[0] == f"[{version}]":
            notes.append(body.strip())
    if len(notes) != 1 or not notes[0]:
        raise SystemExit(
            f"Expected one non-empty ## [{version}] section in CHANGELOG.md"
        )
    return f"v{version}", notes[0]


def copy_doc(stage, name, tag):
    source = ROOT / name

    def link(match):
        # Keep local links offline. Point source-only references at the release, not main.
        path, sep, anchor = match[1].partition("#")
        relative = (source.parent / path).resolve().relative_to(ROOT)
        if relative.as_posix() in DOCS or (stage / relative).exists():
            return match[0]
        if not (ROOT / relative).exists():
            raise SystemExit(f"Broken link in {name}: {path}")
        return f"](https://github.com/weihyo/meruni/blob/{tag}/{relative.as_posix()}{sep}{anchor})"

    text = re.sub(
        r"\]\((?![a-z]+:|#)([^)\s]+)\)", link, source.read_text(encoding="utf-8")
    )
    (stage / name).write_text(text, encoding="utf-8")


def copy_resources(stage, tag):
    for pattern in (
        *NOTICES,
        "src/unicode/generate.mjs",
        "examples/*.c",
        "examples/*.cts",
        "examples/demo.lua",
        "examples/tsconfig.json",
        "fixtures/*.mmd",
        "fixtures/eval/*.mmd",
        "fixtures/diagrams.txt",
        "fixtures/syntax.txt",
    ):
        sources = list(ROOT.glob(pattern))
        if not sources:
            raise SystemExit(f"Missing release resource: {pattern}")
        for source in sources:
            dest = stage / source.relative_to(ROOT)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, dest)

    (stage / "docs").mkdir()
    for name in DOCS:
        copy_doc(stage, name, tag)


def package(target, tag, work, dist):
    stage = work / f"meruni-{tag}-{target}"
    print(f"Building {stage.name}", flush=True)
    subprocess.run(
        [
            "zig",
            "build",
            f"-Dtarget={target}",
            "-Dbindings=true",
            "--release=safe",
            "--prefix",
            stage,
        ],
        cwd=ROOT,
        check=True,
    )
    copy_resources(stage, tag)
    windows = "-windows-" in target
    archive = Path(
        shutil.make_archive(
            str(dist / stage.name), "zip" if windows else "gztar", work, stage.name
        )
    )

    # Check the actual archive, including the targets we cannot execute on this host.
    shutil.unpack_archive(archive, work / "unpacked")
    unpacked = work / "unpacked" / stage.name
    if windows:
        luajit = Path("bin/meruni_native.dll")
        binaries = ["bin/meruni.exe", "bin/meruni.dll", "lib/meruni.lib"]
    else:
        luajit = Path("lib/meruni_native.so")
        ext = "dylib" if target.endswith("-macos") else "so"
        binaries = [
            "bin/meruni",
            f"lib/libmeruni.{ext}",
            "lib/meruni_native.node",
            "lib/lua54/meruni_native.so",
        ]
    for name in [*binaries, luajit]:
        if not (unpacked / name).stat().st_size:
            raise SystemExit(f"{target}: empty {name}")
    for name in ("include/meruni.h", *NOTICES):
        if (unpacked / name).read_bytes() != (ROOT / name).read_bytes():
            raise SystemExit(f"{target}: incorrect {name}")

    # Ship exactly the LuaJIT module from the archive, not a separate build.
    asset = dist / f"meruni-luajit-{tag}-{target}{luajit.suffix}"
    shutil.copyfile(unpacked / luajit, asset)
    return archive, asset


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="require an exact match with the package version")
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / "zig-out/release",
        help="new or empty directory",
    )
    args = parser.parse_args()
    tag, notes = release_info(args.tag)
    output = args.output.absolute()
    if output.exists():
        if not output.is_dir():
            parser.error(f"{output} is not a directory; choose a new --output")
        if any(output.iterdir()):
            parser.error(f"{output} is not empty; choose a new --output")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        work = Path(tmp)
        dist = work / "dist"
        dist.mkdir()
        assets = []
        for target in TARGETS:
            assets.extend(package(target, tag, work, dist))
        notices = dist / "meruni-licenses.txt"
        notices.write_bytes(b"\n".join((ROOT / name).read_bytes() for name in NOTICES))
        assets.append(notices)
        checksums = "".join(
            f"{hashlib.sha256(asset.read_bytes()).hexdigest()}  {asset.name}\n"
            for asset in assets
        )
        (dist / "SHA256SUMS.txt").write_text(checksums, encoding="ascii")
        (dist / "RELEASE.md").write_text(notes + "\n", encoding="utf-8")
        if output.exists():
            output.rmdir()
        dist.rename(output)
    print(f"Release files: {output}")


if __name__ == "__main__":
    main()
