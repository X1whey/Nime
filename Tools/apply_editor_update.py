import base64
import gzip
import lzma
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
tools = root / "Tools"
parts = []
for name in ("preview_new_part1.b64", "preview_new_part2.b64", "preview_new_part3.b64"):
    parts.append((tools / name).read_text().strip())
data = gzip.decompress(base64.b64decode("".join(parts)))
if b"struct PasscodeEditorPreviewView" not in data:
    raise SystemExit("preview decode failed")
target = root / "WallpaperSetter" / "PasscodeEditorPreview.swift"
target.write_bytes(data)
print("PasscodeEditorPreview.swift updated:", len(data), "bytes")

ui_parts = []
for path in sorted(tools.glob("ui_update_*.b64")):
    ui_parts.append(path.read_text().strip())
if ui_parts:
    patch = lzma.decompress(base64.b64decode("".join(ui_parts)))
    result = subprocess.run(["patch", "-p1", "-N"], input=patch, cwd=str(root), capture_output=True)
    print(result.stdout.decode(errors="replace"))
    print(result.stderr.decode(errors="replace"))
    if result.returncode != 0:
        raise SystemExit("UI patch failed")
    print("UI patch applied:", len(ui_parts), "parts")

delta_path = tools / "ui_fix35.b64"
if delta_path.exists():
    patch = lzma.decompress(base64.b64decode(delta_path.read_text().strip()))
    result = subprocess.run(["patch", "-p1", "-N"], input=patch, cwd=str(root), capture_output=True)
    print(result.stdout.decode(errors="replace"))
    print(result.stderr.decode(errors="replace"))
    if result.returncode != 0:
        raise SystemExit("delta patch failed")
    print("Delta patch applied:", len(patch), "bytes")

delta38_path = tools / "ui_fix38.b64"
if delta38_path.exists():
    patch = lzma.decompress(base64.b64decode(delta38_path.read_text().strip()))
    result = subprocess.run(["patch", "-p1", "-N"], input=patch, cwd=str(root), capture_output=True)
    print(result.stdout.decode(errors="replace"))
    print(result.stderr.decode(errors="replace"))
    if result.returncode != 0:
        raise SystemExit("delta38 patch failed")
    print("Delta38 patch applied:", len(patch), "bytes")


test_parts = sorted(tools.glob("ui_fix_test_915_part*.b64"))
if test_parts:
    patch = lzma.decompress(base64.b64decode("".join(p.read_text().strip() for p in test_parts)))
    result = subprocess.run(["patch", "-p1", "-N"], input=patch, cwd=str(root), capture_output=True)
    print(result.stdout.decode(errors="replace"))
    print(result.stderr.decode(errors="replace"))
    if result.returncode != 0:
        raise SystemExit("915x1148 test patch failed")
    print("915x1148 test patch applied:", len(patch), "bytes")
