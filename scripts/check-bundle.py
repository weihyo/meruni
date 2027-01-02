"""Verify the downloaded distribution before executing examples or publishing."""

import hashlib
import json
import os
import sys
from pathlib import Path


def check_bundle(bundle):
    manifest = bundle / "manifest.json"
    dist = bundle / "distribution"
    if set(bundle.iterdir()) != {manifest, dist} or manifest.is_symlink() or dist.is_symlink():
        raise SystemExit("Unexpected release bundle layout")
    raw = manifest.read_bytes()
    if hashlib.sha256(raw).hexdigest() != os.environ["MANIFEST_SHA256"]:
        raise SystemExit("Release manifest digest mismatch")

    files = []
    for path in sorted(dist.iterdir(), key=lambda p: p.name):
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f"Unexpected release entry: {path.name}")
        files.append({
            "path": path.relative_to(bundle).as_posix(),
            "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        })
    if not files or json.loads(raw) != {
        "revision": os.environ["RELEASE_REVISION"],
        "version": os.environ["RELEASE_VERSION"],
        "artifacts": files,
    }:
        raise SystemExit("Release version, revision or files differ from the verified bundle")


if __name__ == "__main__":
    check_bundle(Path(sys.argv[1]))
