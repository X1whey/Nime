import base64
import gzip
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
parts = sorted((root / "Tools").glob("editor_update_part*.b64"))
if parts:
    blob = "".join(part.read_text().strip() for part in parts)
else:
    blob = (root / "Tools" / "editor_update.b64").read_text()
patch = gzip.decompress(base64.b64decode(blob))
patch_path = pathlib.Path("/tmp/nime_editor_update.patch")
patch_path.write_bytes(patch)
subprocess.run(["git", "apply", "--whitespace=nowarn", str(patch_path)], cwd=str(root), check=True)
print("Applied editor update:", len(patch), "bytes")
