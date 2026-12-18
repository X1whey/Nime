import base64
import gzip
import pathlib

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
