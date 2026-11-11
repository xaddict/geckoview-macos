#!/usr/bin/env python3
"""Builds the geckoview Python wheel from a runtime package (tools/package.sh):

    tools/make-wheel.py [dist/GeckoView-...-macos-arm64] [--version 0.1.0]

The wheel holds the ctypes bindings plus an app bundle (launcher, libGeckoView.dylib, the Gecko runtime), so
`geckoview-run script.py` works after `pip install`. It is a platform wheel (py3-none-macosx_11_0_arm64);
about 110 MB compressed, above PyPI's default 100 MB file limit, so publish it elsewhere or ask for an exception.
"""
import argparse, base64, hashlib, os, stat, subprocess, sys, tempfile, zipfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
ap = argparse.ArgumentParser()
ap.add_argument("package", nargs="?")
ap.add_argument("--version", default="0.1.0")
ap.add_argument("--out", default=str(root / "dist"))
a = ap.parse_args()
pkg = Path(a.package) if a.package else sorted((root / "dist").glob("GeckoView-*-macos-arm64"), key=os.path.getmtime)[-1]
tag = "py3-none-macosx_11_0_arm64"
name = f"geckoview-{a.version}"
app = "geckoview/_app/GeckoView.app/Contents"
entries = {}  # wheel path -> (source file, mode)


def add(src, dst, mode=None):
    entries[dst] = (src, mode if mode is not None else (0o755 if os.access(src, os.X_OK) else 0o644))


tmp = tempfile.mkdtemp()
launcher = Path(tmp) / "gv-python"
subprocess.run(["clang", "-target", "arm64-apple-macos11.0", str(root / "bindings/python/launcher.c"), "-o", str(launcher)], check=True)
subprocess.run(["codesign", "--force", "--sign", "-", str(launcher)], check=True, capture_output=True)
add(launcher, f"{app}/MacOS/gv-python", 0o755)
plist = Path(tmp) / "Info.plist"
plist.write_text("""<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>gv-python</string>
<key>CFBundleIdentifier</key><string>org.example.geckoview-python</string>
<key>CFBundleName</key><string>GeckoView</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
""")
add(plist, f"{app}/Info.plist")
add(pkg / "lib/libGeckoView.dylib", f"{app}/MacOS/libGeckoView.dylib", 0o755)
for sub in ("MacOS", "Resources"):
    base = pkg / "runtime/Contents" / sub
    for p in sorted(base.rglob("*")):
        if p.is_file() and not p.is_symlink():
            add(p, f"{app}/{sub}/{p.relative_to(base)}")
for p in (root / "bindings/python/geckoview").glob("*.py"):
    add(p, f"geckoview/{p.name}", 0o644)
add(root / "bindings/python/geckoview_run.py", "geckoview_run.py", 0o644)
for p in ("test-page.html", "test-page-2.html"):
    add(root / "examples/common" / p, f"{app}/Resources/{p}")

dist_info = f"{name}.dist-info"
meta = f"""Metadata-Version: 2.1
Name: geckoview
Version: {a.version}
Summary: GeckoView for macOS: embed Gecko in a native window from Python
License: MPL-2.0
Requires-Python: >=3.10
Platform: macOS arm64
"""
wheel_meta = f"Wheel-Version: 1.0\nGenerator: tools/make-wheel.py\nRoot-Is-Purelib: false\nTag: {tag}\n"
out = Path(a.out) / f"{name}-{tag}.whl"
out.parent.mkdir(parents=True, exist_ok=True)
record = []


def digest(data):
    return "sha256=" + base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()


with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    def put(path, data, mode):
        info = zipfile.ZipInfo(path, (2026, 1, 1, 0, 0, 0))
        info.external_attr = (stat.S_IFREG | mode) << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, data)
        record.append(f"{path},{digest(data)},{len(data)}")

    for dst, (src, mode) in sorted(entries.items()):
        put(dst, Path(src).read_bytes(), mode)
    put(f"{dist_info}/METADATA", meta.encode(), 0o644)
    put(f"{dist_info}/entry_points.txt", b"[console_scripts]\ngeckoview-run = geckoview_run:main\n", 0o644)
    put(f"{dist_info}/WHEEL", wheel_meta.encode(), 0o644)
    record.append(f"{dist_info}/RECORD,,")
    info = zipfile.ZipInfo(f"{dist_info}/RECORD", (2026, 1, 1, 0, 0, 0))
    info.external_attr = (stat.S_IFREG | 0o644) << 16
    z.writestr(info, "\n".join(record) + "\n")
print(f"{out} ({out.stat().st_size // 2**20} MB)")
