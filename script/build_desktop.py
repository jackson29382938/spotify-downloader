#!/usr/bin/env python3
"""Build portable native-platform Qt + helper bundles (no cross-compilation)."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile


def verify_bundle(bundle):
    executable = bundle / ("AppleMusicManager.exe" if os.name == "nt" else "AppleMusicManager")
    if os.name == "nt" and os.environ.get("WINDOWS_SIGNING_THUMBPRINT"):
        for file in (executable, bundle / "helper" / "spotify-helper.exe"):
            subprocess.run([os.environ.get("SIGNTOOL", "signtool"), "verify", "/pa", "/tw", str(file)], check=True)
    environment = {**os.environ, "QT_QPA_PLATFORM": "offscreen"}
    subprocess.run([str(executable), "--smoke-test"], env=environment, cwd=bundle, check=True, timeout=60)


def verify_created_archive(archive, bundle_name):
    # The input is the ZIP this invocation just built. Restore Unix file modes
    # because zipfile's extraction does not preserve executable bits.
    with TemporaryDirectory(prefix="music-manager-package-") as directory, ZipFile(archive) as bundle:
        bundle.extractall(directory)
        if os.name != "nt":
            for member in bundle.infolist():
                mode = member.external_attr >> 16 & 0o777
                if mode and not member.is_dir():
                    (Path(directory) / member.filename).chmod(mode)
        verify_bundle(Path(directory) / bundle_name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", action="store_true", help="Create a portable ZIP")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    version = (root / "VERSION").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("VERSION must contain a numeric major.minor.patch version")
    work = root / ".build" / "desktop"
    dist = root / "dist"
    gui = dist / "AppleMusicManager"
    # All removal/build destinations are fixed generated paths inside this checkout.
    def build(name, entry, output, extras):
        subprocess.run([sys.executable, "-m", "PyInstaller", "--noconfirm", "--clean", "--onedir",
                        "--name", name, "--distpath", str(output), "--workpath", str(work / name),
                        "--specpath", str(work), *extras, str(root / entry)], cwd=root, check=True)

    build("spotify-helper", "desktop_helper.py", work / "helper-dist",
          ["--console", "--collect-all", "yt_dlp", "--collect-all", "yt_dlp_ejs"])
    build("AppleMusicManager", "desktop_app.py", dist, ["--windowed"])
    # On macOS the Qt executable also lives here; this portable folder is the
    # supported output, while the existing SwiftUI build retains its own app bundle.
    shutil.copytree(work / "helper-dist" / "spotify-helper", gui / "helper", dirs_exist_ok=True)
    if os.name == "nt" and (thumbprint := os.environ.get("WINDOWS_SIGNING_THUMBPRINT")):
        timestamp = os.environ.get("WINDOWS_TIMESTAMP_URL", "")
        if not (re.fullmatch(r"[a-fA-F0-9]{40}", thumbprint) and timestamp.startswith("https://")):
            raise ValueError("Set a certificate thumbprint and an HTTPS WINDOWS_TIMESTAMP_URL for signing")
        for file in (gui / "AppleMusicManager.exe", gui / "helper" / "spotify-helper.exe"):
            subprocess.run([os.environ.get("SIGNTOOL", "signtool"), "sign", "/sha1", thumbprint,
                            "/fd", "SHA256", "/tr", timestamp, "/td", "SHA256", str(file)], check=True)
    for name in ("DISCLAIMER.md", "DESKTOP.md", "VERSION"):
        shutil.copy2(root / name, gui / name)
    versions = subprocess.check_output([sys.executable, "-m", "pip", "freeze"], text=True)
    (gui / "build-info.json").write_text(json.dumps({"version": version, "platform": platform.platform(),
        "python": platform.python_version(), "dependencies": versions.splitlines()}, indent=2), encoding="utf-8")
    if args.package:
        archive = shutil.make_archive(str(dist / f"AppleMusicManager-{version}-{platform.system()}-{platform.machine()}"),
                                      "zip", dist, gui.name)
        verify_created_archive(archive, gui.name)
        print(f"Verified extracted package: {archive}")
    else:
        verify_bundle(gui)
        print(f"Verified application: {gui}")


if __name__ == "__main__":
    main()
