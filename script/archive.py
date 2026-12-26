#!/usr/bin/env python3
"""Package only the signed bundle's expected files with neutral ZIP metadata."""
import hashlib
import os
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

FILES = {
    "Contents/Info.plist",
    "Contents/MacOS/OMLXLive",
    "Contents/Resources/AppIcon.icns",
    "Contents/Resources/GradeRules.json",
    "Contents/Resources/omlx-live",
    "Contents/Resources/LICENSE",
    "Contents/_CodeSignature/CodeResources",
}


def inspect_content(name, raw):
    markers = [b"/Users/", b"/private/var/folders/", b"/home/", b"/Volumes/",
               os.fsencode(Path.home()), os.fsencode(Path.cwd())]
    for marker in markers:
        if len(marker) > 1 and any(pattern in raw for pattern in (marker, b"\0".join(bytes([n]) for n in marker))):
            raise ValueError(f"Path metadata detected in {name}")
    if re.search(rb"(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_\w{45,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|sk-[a-zA-Z0-9_-]{25,})", raw):
        raise ValueError(f"Potential credential in {name}")


def create(app, output):
    contents = list(app.rglob("*"))
    if any(p.is_symlink() for p in contents) or {str(p.relative_to(app)) for p in contents if p.is_file()} != FILES:
        raise ValueError("Unexpected bundle contents")
    version = plistlib.loads((app / "Contents/Info.plist").read_bytes())["CFBundleShortVersionString"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError("Unexpected version")
    output.mkdir(parents=True, exist_ok=True)
    dest = output / f"oMLX-Live-v{version}-macOS-arm64.zip"
    with tempfile.TemporaryDirectory(dir=output) as folder:
        archive = Path(folder) / dest.name
        with zipfile.ZipFile(archive, "w") as z:
            for file in sorted(FILES):
                data = (app / file).read_bytes()
                inspect_content(file, data)
                info = zipfile.ZipInfo(f"{app.name}/{file}")
                info.create_system = 3
                info.external_attr = (stat.S_IFREG | (0o755 if "/MacOS/" in file else 0o644)) << 16
                z.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        with zipfile.ZipFile(archive) as z:
            if z.testzip() is not None:
                raise ValueError("ZIP CRC mismatch")
        check = Path(folder) / "verify"
        subprocess.run(["/usr/bin/unzip", "-qq", str(archive), "-d", str(check)], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", str(check / app.name)], check=True)
        if not os.access(check / app.name / "Contents/MacOS/OMLXLive", os.X_OK):
            raise ValueError("Lost executable permissions")
        archive.replace(dest)
    digest = hashlib.sha256(dest.read_bytes()).hexdigest()
    (output / "SHA256SUMS.txt").write_text(f"{digest}  {dest.name}\n", encoding="ascii")
    print(f"{digest}  {dest.name}")


if __name__ == "__main__":
    create(Path(sys.argv[1]), Path(sys.argv[2]))
