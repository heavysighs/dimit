#!/usr/bin/env python3
"""Mojave gate: fail if any Mach-O binary in the app bundle declares a
minimum macOS newer than 10.14, or if Info.plist LSMinimumSystemVersion
is newer than 10.14. Same gate pattern as the KCC/FMD2/HaruNeko forks.

Usage: check-mojave.py path/to/Dimit.app
Requires: pip install lief
"""
import plistlib
import sys
from pathlib import Path

import lief

MAX_VERSION = (10, 14)


def parse_version(text):
    parts = [int(p) for p in str(text).split(".") if p.isdigit()]
    return tuple((parts + [0, 0])[:2])


def binary_min_versions(path):
    """Yield (arch, min_version_tuple) for every slice of a Mach-O file."""
    parsed = lief.parse(str(path))
    if parsed is None:
        return
    binaries = []
    if hasattr(parsed, "at"):  # fat binary
        binaries = [parsed.at(i) for i in range(parsed.size)]
    else:
        binaries = [parsed]
    for binary in binaries:
        for command in binary.commands:
            name = str(command.command)
            if "VERSION_MIN_MACOSX" in name or "BUILD_VERSION" in name:
                version = tuple(getattr(command, "version", []) or [])
                if version:
                    yield str(binary.header.cpu_type), tuple((list(version) + [0, 0])[:2])


def main():
    if len(sys.argv) != 2:
        print("usage: check-mojave.py path/to/App.app", file=sys.stderr)
        return 2
    app = Path(sys.argv[1])
    failures = []
    checked = 0

    plist_path = app / "Contents" / "Info.plist"
    with open(plist_path, "rb") as fh:
        plist = plistlib.load(fh)
    minimum = plist.get("LSMinimumSystemVersion")
    if minimum is None:
        failures.append("Info.plist has no LSMinimumSystemVersion")
    elif parse_version(minimum) > MAX_VERSION:
        failures.append(f"LSMinimumSystemVersion {minimum} > 10.14")
    else:
        print(f"Info.plist LSMinimumSystemVersion: {minimum} OK")

    for path in sorted(app.rglob("*")):
        if not path.is_file() or path.is_symlink():
            continue
        with open(path, "rb") as fh:
            magic = fh.read(4)
        if magic not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xce\xfa\xed\xfe"):
            continue
        for arch, version in binary_min_versions(path):
            checked += 1
            rel = path.relative_to(app)
            status = "OK" if version <= MAX_VERSION else "FAIL"
            print(f"{status} {rel} [{arch}] min macOS {version[0]}.{version[1]}")
            if version > MAX_VERSION:
                failures.append(f"{rel} [{arch}] min macOS {version[0]}.{version[1]} > 10.14")

    print(f"checked {checked} Mach-O slices")
    if checked == 0:
        failures.append("no Mach-O binaries found — wrong path?")
    if failures:
        print("\nMOJAVE GATE FAILED:")
        for failure in failures:
            print(f"  - {failure}")
        return 1
    print("MOJAVE GATE PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
