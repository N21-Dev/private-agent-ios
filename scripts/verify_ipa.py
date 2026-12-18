"""Check the actual iPhone package on the build host or after downloading it."""

import argparse
import hashlib
import plistlib
import struct
from pathlib import Path
from zipfile import BadZipFile, ZipFile

APP = "Payload/PrivateAgent.app/"


def verify(path: Path, build: str) -> str:
    with ZipFile(path) as ipa:
        damaged = ipa.testzip()
        if damaged:
            raise ValueError(f"Damaged entry: {damaged}")
        info = plistlib.loads(ipa.read(APP + "Info.plist"))
        expected = {
            "CFBundleIdentifier": "dev.xiaoyn.privateagent",
            "CFBundleExecutable": "PrivateAgent",
            "CFBundleVersion": build,
            "MinimumOSVersion": "17.0",
            "BGTaskSchedulerPermittedIdentifiers": ["dev.xiaoyn.privateagent.refresh"],
        }
        for key, value in expected.items():
            if info.get(key) != value:
                raise ValueError(f"{key}: expected {value!r}, got {info.get(key)!r}")
        if "fetch" not in info.get("UIBackgroundModes", []):
            raise ValueError("Background fetch is missing")
        with ipa.open(APP + info["CFBundleExecutable"]) as executable:
            # The iOS 17 device target ships a single 64-bit ARM Mach-O executable.
            magic, cpu, _, kind = struct.unpack("<4I", executable.read(16))
            if (magic, cpu, kind) != (0xFEEDFACF, 0x0100000C, 2):
                raise ValueError(f"Expected arm64 Mach-O executable, got {magic:#x}/{cpu:#x}/{kind}")
        if not ipa.getinfo(APP + "Assets.car").file_size:
            raise ValueError("Empty asset catalog")
        return info["CFBundleShortVersionString"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("build", help="Expected GitHub Actions run number")
    args = parser.parse_args()
    try:
        version = verify(args.ipa, args.build)
    except (BadZipFile, KeyError, ValueError, OSError, plistlib.InvalidFileException, struct.error) as error:
        parser.error(str(error))
    print(f"PrivateAgent {version} ({args.build}), arm64, iOS 17.0+")
    print("IPA SHA-256:", hashlib.sha256(args.ipa.read_bytes()).hexdigest())
