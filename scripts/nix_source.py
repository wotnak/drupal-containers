#!/usr/bin/env python3
"""Copy only build sources and generated inputs into an untracked Nix flake."""

import argparse
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile


def _kind(path):
    mode = path.lstat().st_mode
    if stat.S_ISLNK(mode):
        raise ValueError(f"Nix source paths must not be symlinks: {path}")
    if stat.S_ISREG(mode):
        return "file"
    if stat.S_ISDIR(mode):
        return "directory"
    raise ValueError(f"Nix source paths must be regular files or directories: {path}")


def _ignored(name):
    return (name in {".git", ".env", "__pycache__"}
            or name.startswith(".env.") or name.endswith((".pyc", ".pyo")))


def _copy(source, destination):
    if _kind(source) == "directory":
        destination.mkdir()
        for child in sorted(source.iterdir()):
            if not _ignored(child.name):
                _copy(child, destination / child.name)
        shutil.copystat(source, destination)
    else:
        shutil.copy2(source, destination)


def packages_input():
    """Resolve main once so the same archive survives later branch updates."""
    local = os.environ.get("DRUPAL_PACKAGES_PATH")
    if local:
        return f"path:{Path(local).resolve()}"

    # Nix 2.35 cannot read SHA-256 Git revisions through its GitHub fetcher.
    repo = "https://github.com/wotnak/drupal-nix-packages"
    result = subprocess.run(
        ["git", "ls-remote", "--exit-code", f"{repo}.git", "refs/heads/main"],
        text=True, stdout=subprocess.PIPE,
    )
    if result.returncode or not result.stdout.strip():
        raise ValueError(f"Could not resolve main in {repo}")
    revision = result.stdout.split()[0]
    return f"{repo}/archive/{revision}.tar.gz"


def flake_ref(source: Path) -> str:
    return f"path:{source}"


def snapshot(root: Path, *, release=True) -> Path:
    """Snapshot the image flake without changing Git's index or copying dotenv files."""
    root = Path(root)
    if _kind(root) != "directory":
        raise ValueError(f"Expected a source directory: {root}")
    root = root.resolve()
    inputs = root / ".build-inputs"
    if release and (inputs.exists() or inputs.is_symlink()):
        if _kind(inputs) != "directory":
            raise ValueError(f"Expected a directory: {inputs}")

    build = root / "build"
    if build.exists() or build.is_symlink():
        if _kind(build) != "directory":
            raise ValueError(f"Expected a build directory: {build}")
    else:
        build.mkdir()
    destination = build / ("nix-source" if release else "drupal-source")
    if destination.exists() or destination.is_symlink():
        if _kind(destination) != "directory":
            raise ValueError(f"Expected a snapshot directory: {destination}")

    temporary = Path(tempfile.mkdtemp(prefix=".nix-source-", dir=build))
    previous = None
    try:
        for name in ("flake.nix", "default.nix", "images"):
            _copy(root / name, temporary / name)
        if release and inputs.is_dir():
            _copy(inputs, temporary / ".build-inputs")
        # A release refreshes its lock without modifying the standalone flake.
        lock = inputs / "flake.lock"
        _copy(lock if release and lock.exists() else root / "flake.lock", temporary / "flake.lock")

        if destination.exists():
            # Reserve an unused sibling name for rollback if publication fails.
            previous = Path(tempfile.mkdtemp(prefix=".nix-source-old-", dir=build))
            previous.rmdir()
            destination.rename(previous)
        try:
            temporary.rename(destination)
        except BaseException:
            if previous is not None:
                backup = previous
                previous = None
                backup.rename(destination)
            raise
    finally:
        if temporary.exists():
            shutil.rmtree(temporary)
        if previous is not None and previous.exists():
            shutil.rmtree(previous)
    return destination


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--packages-input", action="store_true", help="Print the local override or current main archive")
    mode.add_argument("--standalone", action="store_true", help="Exclude generated farmOS release inputs")
    args = parser.parse_args(argv)
    try:
        print(packages_input() if args.packages_input else flake_ref(snapshot(args.root, release=not args.standalone)))
    except (OSError, ValueError) as error:
        print(f"Could not prepare Nix source: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
