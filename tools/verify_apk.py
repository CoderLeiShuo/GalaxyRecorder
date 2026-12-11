"""Verify a freshly built Android APK and emit the release build-info JSON.

Usage:
    python tools/verify_apk.py <apk> [--out output/build-info-0.8.5.json]

The script performs static checks only (no code execution):
  * SHA-256 of the archive
  * zip CRC integrity
  * 16 KB zip alignment (zipalign) and APK signature (apksigner)
  * ELF p_align of the packaged native library
  * the packaged native library / frontend assets against the local build output
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import zipfile
from datetime import datetime, timezone, timedelta
from pathlib import Path

# Certificate of the debug keystore used by every previous test build.
REFERENCE_CERT_SHA256 = "c05531d9229ed474d85cbb2c32f8bfe8ee775a5e3711c448315490a3ce345c0e"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def elf_load_alignment(data: bytes) -> list[int]:
    """Return p_align for every PT_LOAD segment of a 64-bit ELF."""
    if data[:4] != b"\x7fELF" or data[4] != 2:
        return []
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize = struct.unpack_from("<H", data, 54)[0]
    e_phnum = struct.unpack_from("<H", data, 56)[0]
    aligns = []
    for index in range(e_phnum):
        offset = e_phoff + index * e_phentsize
        p_type = struct.unpack_from("<I", data, offset)[0]
        p_align = struct.unpack_from("<Q", data, offset + 48)[0]
        if p_type == 1:  # PT_LOAD
            aligns.append(p_align)
    return aligns


def sdk_tool(sdk: Path, name: str) -> Path | None:
    build_tools = sorted((sdk / "build-tools").glob("*"), reverse=True)
    for folder in build_tools:
        candidate = folder / name
        if candidate.exists():
            return candidate
    return None


def run(command: list[str]) -> tuple[int, str]:
    proc = subprocess.run(command, capture_output=True, text=True, errors="replace")
    return proc.returncode, (proc.stdout or "") + (proc.stderr or "")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("apk", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--native", type=Path, help="locally built .so to compare against")
    parser.add_argument("--dist", type=Path, help="frontend dist folder to compare against")
    parser.add_argument("--version", default="0.8.5")
    parser.add_argument("--version-code", type=int, default=8005)
    parser.add_argument("--sdk", default=os.environ.get("ANDROID_HOME", ""))
    args = parser.parse_args()

    apk = args.apk.resolve()
    raw = apk.read_bytes()
    archive = zipfile.ZipFile(apk)
    names = archive.namelist()

    info: dict = {
        "File": apk.name,
        "ProductName": "吉行影记",
        "Version": args.version,
        "VersionCode": args.version_code,
        "BuiltAt": datetime.now(timezone(timedelta(hours=8))).isoformat(timespec="seconds"),
        "Stack": "Tauri 2 + React + TypeScript + Rust; Android Kotlin media and network plugins",
        "Bytes": len(raw),
        "MiB": round(len(raw) / 1024 / 1024, 2),
        "SHA256": sha256(apk),
    }

    # ---------------------------------------------------------------- signature
    sdk = Path(args.sdk) if args.sdk else None
    if sdk:
        apksigner = sdk_tool(sdk, "apksigner.bat")
        if apksigner:
            code, output = run([str(apksigner), "verify", "--print-certs", str(apk)])
            info["SignatureVerified"] = code == 0
            match = re.search(r"SHA-256 digest: ([0-9a-fA-F]+)", output)
            if match:
                cert = match.group(1).lower()
                info["SigningCertificateSHA256"] = cert
                info["SignatureCompatibleWith084"] = cert == REFERENCE_CERT_SHA256
        zipalign = sdk_tool(sdk, "zipalign.exe")
        if zipalign:
            code, _ = run([str(zipalign), "-c", "-P", "16", "-v", "4", str(apk)])
            info["ZipAlignment16KBVerified"] = code == 0

    # ------------------------------------------------------------------- zip/elf
    info["ZipCRCVerified"] = archive.testzip() is None
    libs = [n for n in names if n.startswith("lib/") and n.endswith(".so")]
    info["NativeLibraries"] = libs
    native_bytes = 0
    native_digest = hashlib.sha256()
    for name in libs:
        blob = archive.read(name)
        native_bytes += len(blob)
        native_digest.update(blob)
    info["NativeLibraryBytes"] = native_bytes
    info["NativeLibrarySHA256"] = native_digest.hexdigest()
    for name in libs:
        if "galaxy_recorder_lib" in name:
            info["ElfLoadAlignment"] = elf_load_alignment(archive.read(name))
            break

    if args.native and args.native.exists():
        info["PackagedNativeMatchesBuild"] = sha256(args.native) == hashlib.sha256(
            archive.read(next(n for n in libs if "galaxy_recorder_lib" in n))
        ).hexdigest()

    # ----------------------------------------------------------------- frontend
    # On Android the web assets are embedded into the native library, not stored
    # as separate APK assets, so they are checked inside the .so.
    frontend = sorted(n for n in names if n.startswith("assets/") and n.endswith((".js", ".css")))
    info["AndroidAssetFiles"] = sorted(n for n in names if n.startswith("assets/"))
    info["TauriConfigAssetPresent"] = "assets/tauri.conf.json" in names
    native_blob = b""
    for name in libs:
        if "galaxy_recorder_lib" in name:
            native_blob = archive.read(name)
            break
    if args.dist and args.dist.exists():
        local_assets = args.dist / "assets"
        local = sorted(
            p.name for p in local_assets.glob("*") if p.suffix in (".js", ".css")
        ) if local_assets.is_dir() else []
        info["PackagedFrontendAssets"] = local
        info["PackagedFrontendMatchesBuild"] = all(
            name.encode() in native_blob for name in local
        ) if local else False
        info["PackagedFrontendEmbeddedInNativeLibrary"] = info["PackagedFrontendMatchesBuild"]

    info["Installed"] = False
    info["LaunchVerified"] = False
    info["VehicleVerified"] = False

    text = json.dumps(info, ensure_ascii=False, indent=2)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(text + "\n", encoding="utf-8")
        print(f"wrote {args.out}")
    print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
